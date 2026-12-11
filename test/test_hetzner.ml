(* Hetzner's own settings: where each operation sends its request, how
   errors are retried, and how actions are read again. *)

module H = Hetzner_api
module R = Openapi_runner

let where name (op : _ Openapi_runtime.op) =
  Printf.printf "%s: %s %s\n" name
    (Option.value op.base_url ~default:"(the API's)")
    op.path

let verdict name ~status ?(headers = []) body =
  let v = H.Api.retry_rules.classify ~now:1_000_000. ~status ~headers body in
  Printf.printf "%s: %s\n" name
    (match v with
    | R.Retry.Fail -> "fail"
    | Retry { delay; safe } ->
        Printf.sprintf "retry, delay %s, safe %b"
          (match delay with
          | Some d -> Printf.sprintf "%g" d
          | None -> "backoff")
          safe
    | Rate_limit { delay; _ } ->
        Printf.sprintf "rate limit, delay %s"
          (match delay with
          | Some d -> Printf.sprintf "%g" d
          | None -> "backoff"))

let error code =
  Printf.sprintf {|{"error":{"code":%S,"message":"m","details":{}}}|} code

let action json =
  match Jsont_bytesrw.decode_string H.Actions.Action.jsont json with
  | Ok a -> a
  | Error _ -> failwith "action: not decoded"

let action_json ~status ~resource ?(error = "null") () =
  Printf.sprintf
    {|{"id":7,"command":"start_server","status":%S,"progress":0,"started":"2026-12-01T10:00:00Z","finished":null,"resources":[{"id":42,"type":%S}],"error":%s}|}
    status resource error

let () =
  print_endline "== Base URLs";
  Printf.printf "client default: %s\n"
    (Option.value H.Api.base_url ~default:"none");
  where "Servers.list" (H.Servers.list ());
  where "Server_actions.poweron" (H.Server_actions.poweron ~id:42L ());
  where "Storage_boxes.list" (H.Storage_boxes.list ());
  where "Inference_tokens.get" (H.Inference_tokens.get ~id:"tok" ());
  print_endline "== Retries";
  verdict "409 conflict" ~status:409 (error "conflict");
  verdict "409 uniqueness_error" ~status:409 (error "uniqueness_error");
  verdict "423 locked" ~status:423 (error "locked");
  verdict "429 with RateLimit-Reset an hour away" ~status:429
    ~headers:
      [
        ("RateLimit-Limit", "3600");
        ("RateLimit-Remaining", "0");
        ("RateLimit-Reset", "1003600");
      ]
    (error "rate_limit_exceeded");
  verdict "503" ~status:503 (error "unavailable");
  verdict "404" ~status:404 (error "not_found");
  print_endline "== Actions";
  let show name a =
    match Hetzner_actions.finished a with
    | Some _ -> Printf.printf "%s: ended\n" name
    | None -> Printf.printf "%s: running\n" name
    | exception Hetzner_actions.Failed a ->
        Printf.printf "%s: failed, %s\n" name (Hetzner_actions.message a)
  in
  show "running" (action (action_json ~status:"running" ~resource:"server" ()));
  show "success" (action (action_json ~status:"success" ~resource:"server" ()));
  show "error"
    (action
       (action_json ~status:"error" ~resource:"server"
          ~error:{|{"code":"action_failed","message":"Action failed"}|} ()));
  show "unknown status"
    (action (action_json ~status:"paused" ~resource:"server" ()));
  where "read again, a server's"
    (Hetzner_actions.get
       (action (action_json ~status:"running" ~resource:"server" ())));
  where "read again, a Storage Box's"
    (Hetzner_actions.get
       (action (action_json ~status:"running" ~resource:"storage_box" ())))
