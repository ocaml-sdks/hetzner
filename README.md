# OCaml bindings for Hetzner's API

This repository lets you manage Hetzner's cloud from OCaml:

- **Every operation** of the Cloud API, at `api.hetzner.cloud`: servers,
  volumes, networks, load balancers, firewalls, DNS zones and the rest,
  in modules such as `Hetzner_api.Servers` and
  `Hetzner_api.Server_actions`.
- **Every operation** of the Hetzner API, at `api.hetzner.com`: Storage
  Boxes and inference tokens, in modules such as
  `Hetzner_api.Storage_boxes`.
- **Actions**: a request that changes something, such as starting a
  server, returns an action that Hetzner runs in the background. The
  runners wait for it to end.

That is every operation of both APIs, generated from Hetzner's two OpenAPI
specifications with their documentation. One client sends them, with
Lwt, Eio or Async, natively or, with Lwt, in JavaScript and
WebAssembly. It follows Hetzner's pages, and retries requests as
Hetzner asks.

The generator, the runtime and the runners are a separate project,
[openapi-gen](https://github.com/ocaml-sdks/openapi-gen).

## Getting started

The packages are not released yet. Pin them from this repository, from
openapi-gen, and from navette, whose httpc sends the requests:

<!-- $MDX skip -->
```sh
for p in navette-kit navette-wire navette-httpc navette-httpd navette-lwt navette-eio navette-async; do
  opam pin add -n $p.0.1 git+https://github.com/ocaml-sdks/navette.git
done
opam pin add -n git+https://github.com/ocaml-sdks/openapi-gen.git
opam pin add -n git+https://github.com/ocaml-sdks/hetzner.git
opam install hetzner-api-lwt
```

### Listing your servers

This program prints the name, status and IPv4 address of each server
in your project. Its `dune` file:

<!-- $MDX skip -->
```dune
(executable
 (name main)
 (libraries hetzner-api hetzner-api-lwt lwt.unix))
```

and `main.ml`:

```ocaml
module H = Hetzner_api

let print (s : H.Servers.Server.t) =
  let ip = match s.public_net.ipv4 with Some v4 -> v4.ip | None -> "no IPv4" in
  Printf.printf "%s: %s, %s\n" s.name (H.Servers.Server_status.to_string s.status) ip

let () =
  let client = Hetzner_lwt.Client.from_env () in
  List.iter print (Lwt_main.run (Hetzner_lwt.all client (H.Servers.list ())))
```

`H.Servers.list` describes the request, and `Hetzner_lwt.all` sends it,
decodes the answer and asks for the next page until there is none.

`Client.from_env` reads an API token in `HCLOUD_TOKEN`, as Hetzner's
`hcloud` tool does. You create one in the Cloud Console, under your
project's Security settings; it works for both APIs. Set
`HCLOUD_LOG=debug` to see each request on stderr, without the token.
`HCLOUD_LOG=trace` also prints the bodies of requests and responses, the
first 4 KB of each. They hold whatever the API exchanges, secrets
included, so use `trace` to debug, not in logs that others read.

### Creating a server, and waiting for it

Creating a server returns at once, before the server is ready. The
answer has the new server, an action that tracks its creation, and the
actions that follow, such as starting it. `Hetzner_lwt.wait_all` waits
for each action to end:

```ocaml
let create client name =
  let body = H.Servers.Create_body.make ~name ~server_type:"cx23" ~image:"ubuntu-24.04" ~location:"nbg1" () in
  let open Lwt.Syntax in
  let* r = Hetzner_lwt.run client (H.Servers.create ~body ()) in
  let+ _ = Hetzner_lwt.wait_all client (r.action :: r.next_actions) in
  r.server.id
```

The other changes work the same way. `H.Server_actions.poweroff`,
`H.Volume_actions.attach` or `H.Firewall_actions.set_rules` each return
an action, and `Hetzner_lwt.wait` waits for it:

```ocaml
let restart client id =
  let open Lwt.Syntax in
  let* r = Hetzner_lwt.run client (H.Server_actions.reboot ~id ()) in
  let+ a = Hetzner_lwt.wait client r.action in
  Option.iter (fun t -> print_endline ("rebooted at " ^ Ptime.to_rfc3339 t)) a.finished
```

`wait` reads the action again at once, then after a second, then less
and less often, up to every 20 seconds. With `~deadline`, it gives up after that
many seconds, and fails with `Hetzner_lwt.Error (Poll_timeout _)`.

### When an action fails

An action ends in `success` or in `error`. When it ends in error, `wait`
fails with `Hetzner_actions.Failed`, which holds the action, its error
code and its message:

```ocaml
let power_on client id =
  Lwt.catch
    (fun () ->
      Lwt.bind (Hetzner_lwt.run client (H.Server_actions.poweron ~id ())) (fun r ->
          Lwt.map ignore (Hetzner_lwt.wait client r.action)))
    (function
      | Hetzner_actions.Failed a ->
          let code = match a.error with Some e -> e.code | None -> "?" in
          Lwt.return (prerr_endline ("could not start the server: " ^ code))
      | e -> Lwt.fail e)
```

### Errors, retries and rate limits

A request that fails raises `Hetzner_lwt.Error`, whose argument says
what went wrong: `Status` for an error the API answered, with its code,
such as `not_found` or `uniqueness_error`, and its message;
`Rate_limited` for a rate limit once retries are spent; `Transport` when
no answer came. `Openapi_runner.pp_error` prints them:

```ocaml
let delete_key client id =
  Lwt.catch
    (fun () -> Hetzner_lwt.run client (H.Ssh_keys.delete ~id ()))
    (function
      | Hetzner_lwt.Error e -> Lwt.return (Format.eprintf "%Ld: %a@." id Openapi_runner.pp_error e)
      | e -> Lwt.fail e)
```

A request is retried twice at most:

- after a `409` whose code is `conflict`, which Hetzner sends when
  another request is changing the same resource, and asks you to try
  again;
- after a rate limit, about half a second later, then about a second.
  A project may send 3,600 requests an hour, and once it has sent them
  all, it gets one more each second. A program that keeps sending too
  many fails with `Rate_limited`;
- after a network error, a `408` or a `5xx`, but only for requests that
  can be sent twice, such as reading or deleting. A request that
  creates something is not sent again, since it may have been performed.

`Hetzner_lwt.Client.make ~retry` changes that, and
`Hetzner_lwt.Client.with_ ~retry` gives a copy of a client another
retry policy for some calls.

### Storage Boxes and inference tokens

The Hetzner API, at `api.hetzner.com`, has its own operations, which
take the same token. The functions of `H.Storage_boxes`,
`H.Storage_box_actions`, `H.Inference_tokens` and the others like them
send their requests there; the client needs nothing more:

```ocaml
let storage_boxes client =
  Lwt.map
    (List.map (fun (b : H.Storage_boxes.Storage_box.t) -> b.name))
    (Hetzner_lwt.all client (H.Storage_boxes.list ()))
```

Their actions are actions too, and `wait` reads them where they are.

### With Eio or Async

`hetzner-api-eio` and `hetzner-api-async` have the same functions, in
`Hetzner_eio` and `Hetzner_async`. With Eio, a client needs a switch,
which holds its connections, the network and a clock:

```ocaml
let eio_servers () =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let conn = Openapi_eio.make ~sw ~net:(Eio.Stdenv.net env) ~clock:(Eio.Stdenv.clock env) () in
  let client = Hetzner_eio.Client.from_env conn in
  List.iter (fun (s : H.Servers.Server.t) -> print_endline s.name) (Hetzner_eio.all client (H.Servers.list ()))
```

## The packages

| Package | What it has |
|---|---|
| `hetzner-api` | The operations and their types, with no I/O; `hetzner-api.actions`, which says whether an action has ended and how to read it again |
| `hetzner-api-lwt` | The runner for Lwt. Natively, it sends the requests with httpc; link `openapi-lwt-js` in JavaScript |
| `hetzner-api-eio` | The runner for Eio (OCaml 5.1 or later) |
| `hetzner-api-async` | The runner for Async (OCaml 5.1 or later) |

## Working on the bindings

`api/` is generated, and committed so that building the packages needs
neither the specifications nor the generator:

- `gen/gen-api.sh` regenerates it from `gen/spec/cloud.json` and
  `gen/spec/hetzner.json`, with the front end in `gen/src/`. Its
  `prepare.ml` makes the two specifications one: each operation of the
  Hetzner API gets its server, and a schema written out in several
  operations, such as a server, becomes one type. `hetzner_gen.ml`
  holds what the specifications do not say: the token, the pages, the
  retries and the function names.
- `gen/update-spec.sh` fetches the latest specifications, regenerates
  `api/` and lists what changed. A weekly workflow runs it and opens a
  pull request when something changed.

Development uses a checkout of openapi-gen, linked as `openapi-gen`:

<!-- $MDX skip -->
```sh
git clone https://github.com/ocaml-sdks/openapi-gen.git ../openapi-gen
ln -s ../openapi-gen openapi-gen
dune build
dune test
```

The checks:

- `checks/local/run.sh` lists pages, retries a conflict and waits for
  actions, through the three runners, against a local stand-in for the
  API, with no token and no network.
- `checks/live/check.exe` works on your project, with your token: it
  reads locations, server types and prices, then creates, changes and
  deletes an SSH key, a network and a firewall, which cost nothing. With
  `--server`, it also creates a server of the smallest type, starts and
  stops it, and deletes it, which costs a few cents.

## License

ISC, for the code of this repository. Hetzner's specifications, in
`gen/spec/`, are Hetzner's, published at
[docs.hetzner.cloud](https://docs.hetzner.cloud); they name no licence.
