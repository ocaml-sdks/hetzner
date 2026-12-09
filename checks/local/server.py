"""A stand-in for Hetzner's API, for checks/local.

python3 server.py PORT. Every request must carry Authorization: Bearer
test, or gets a 401 with Hetzner's error body.

  GET  /ssh_keys?page=N        three pages of SSH keys, the last with
                               next_page null; with name=limited, a 429
                               the first time, whose RateLimit-Reset is
                               an hour away, as Hetzner sends when none
                               of the hour's requests is left
  POST /ssh_keys               name "busy": a 409 conflict the first time,
                               then created; name "taken": a 409
                               uniqueness_error, always; else created
  POST /servers/ID/actions/poweron
                               action 100+ID, running
  GET  /actions/ID             101: running twice, then success;
                               102: running, then error
  GET  /storage_boxes/actions/ID
                               success (only actions on Storage Boxes
                               are read here)
  POST /storage_boxes/ID/actions/change_protection
                               action 200+ID on a storage_box, running
"""

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

KEYS = [["alice", "bob"], ["carol"], ["dave"]]
reads = {}
busy = {"done": False}
limited = {"done": False}


def key(i, name):
    return {"id": i, "name": name, "fingerprint": "b7:2f:30:a0:2f:6c:58:6c:21:04:58:61:ba:06:3b:2c",
            "public_key": "ssh-ed25519 AAAA " + name, "labels": {}, "created": "2026-12-01T10:00:00Z"}


def action(i, command, status, resource="server", rid=1, error=None):
    return {"id": i, "command": command, "status": status, "progress": 100 if status != "running" else 50,
            "started": "2026-12-01T10:00:00Z",
            "finished": None if status == "running" else "2026-12-01T10:00:05Z",
            "resources": [{"id": rid, "type": resource}], "error": error}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def error(self, status, code, message):
        self.send(status, {"error": {"code": code, "message": message, "details": {}}})

    def authorised(self):
        if self.headers.get("Authorization") != "Bearer test":
            self.error(401, "unauthorized", "unable to authenticate")
            return False
        return True

    def do_GET(self):
        if not self.authorised():
            return
        u = urlparse(self.path)
        parts = [p for p in u.path.split("/") if p]
        if parts == ["ssh_keys"] and parse_qs(u.query).get("name") == ["limited"] and not limited["done"]:
            limited["done"] = True
            data = json.dumps({"error": {"code": "rate_limit_exceeded", "message": "limit of 3600 requests per hour reached",
                                         "details": {}}}).encode()
            self.send_response(429)
            self.send_header("Content-Type", "application/json")
            self.send_header("RateLimit-Limit", "3600")
            self.send_header("RateLimit-Remaining", "0")
            self.send_header("RateLimit-Reset", str(int(time.time()) + 3600))
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        elif parts == ["ssh_keys"]:
            page = int(parse_qs(u.query).get("page", ["1"])[0])
            names = KEYS[page - 1]
            keys = [key(page * 10 + j, n) for j, n in enumerate(names)]
            nxt = page + 1 if page < len(KEYS) else None
            self.send(200, {"ssh_keys": keys, "meta": {"pagination": {
                "page": page, "per_page": 2, "previous_page": page - 1 if page > 1 else None,
                "next_page": nxt, "last_page": len(KEYS), "total_entries": 4}}})
        elif len(parts) == 2 and parts[0] == "actions":
            i = int(parts[1])
            n = reads[i] = reads.get(i, 0) + 1
            if i == 101:
                self.send(200, {"action": action(i, "start_server", "running" if n < 3 else "success")})
            elif i == 102:
                err = {"code": "action_failed", "message": "Action failed"}
                self.send(200, {"action": action(i, "start_server", "running" if n < 2 else "error", rid=2,
                                                 error=None if n < 2 else err)})
            else:
                self.error(404, "not_found", "action not found")
        elif len(parts) == 3 and parts[:2] == ["storage_boxes", "actions"]:
            i = int(parts[2])
            self.send(200, {"action": action(i, "change_protection", "success", "storage_box", i - 200)})
        else:
            self.error(404, "not_found", "no such path: " + u.path)

    def do_POST(self):
        if not self.authorised():
            return
        n = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(n) or b"{}")
        parts = [p for p in urlparse(self.path).path.split("/") if p]
        if parts == ["ssh_keys"]:
            name = body.get("name")
            if name == "busy" and not busy["done"]:
                busy["done"] = True
                self.error(409, "conflict", "another request is running on this resource")
            elif name == "taken":
                self.error(409, "uniqueness_error", "SSH key with the same fingerprint already exists")
            else:
                self.send(201, {"ssh_key": key(99, name)})
        elif len(parts) == 4 and parts[0] == "servers" and parts[2:] == ["actions", "poweron"]:
            i = int(parts[1])
            self.send(201, {"action": action(100 + i, "start_server", "running", rid=i)})
        elif len(parts) == 4 and parts[0] == "storage_boxes" and parts[2:] == ["actions", "change_protection"]:
            i = int(parts[1])
            self.send(201, {"action": action(200 + i, "change_protection", "running", "storage_box", i)})
        else:
            self.error(404, "not_found", "no such path")


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
