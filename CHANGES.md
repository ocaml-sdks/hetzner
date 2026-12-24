## 0.1.0 (unreleased)

First release, with openapi-gen 0.1.0.

- `hetzner-api`: the 232 operations of Hetzner's Cloud API
  (`api.hetzner.cloud`) and Hetzner API (`api.hetzner.com`: Storage
  Boxes and inference tokens), in 40 groups such as `Servers`,
  `Server_actions` and `Storage_boxes`, with a type and a jsont codec
  for each of their schemas, generated from Hetzner's two OpenAPI
  specifications. A schema that the specifications write out in several
  operations, such as a server or an action, is one type. The operations
  of the Hetzner API carry its base URL.
- `hetzner-api.actions`: whether an action has ended, raising
  `Hetzner_actions.Failed` if it ended in error, and the request that
  reads it again, on the API that runs it.
- `hetzner-api-lwt`, `hetzner-api-eio` and `hetzner-api-async`: the
  runners of openapi-gen with Hetzner's base URL, the token from
  `HCLOUD_TOKEN` as a bearer token, Hetzner's pages, and retries after a
  `409 conflict` and, with backoff, after a rate limit; `wait` and
  `wait_all` wait for actions to end.
- A codec is built when it is first used, so that a program in
  JavaScript or WebAssembly links only the codecs that it uses.
- The runners send their requests with httpc (ocaml-sdks/navette), which
  is openapi-gen's default: a native program needs no backend of its own.
  With Eio, `Openapi_eio.make` takes a switch, which holds the
  connections.
  Plain http only goes to this machine and its local link, unless the
  client is made with `~allow_http:true`, as for a mock server on
  another host.
