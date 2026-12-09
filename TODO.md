# To do

The work planned on the Hetzner SDK. A finished item is deleted from
this list: [CHANGES.md](CHANGES.md) says what was done. The work on the
generator and the runners is in
[openapi-gen's list](https://github.com/ocaml-sdks/openapi-gen/blob/main/TODO.md).

## Release

- **Release 0.1.0**, with openapi-gen.

## Bindings

- **Live check**: `checks/live/check.exe` has not been run yet, with or
  without `--server`.
- **Inference tokens**: the specification does not declare the `id` of
  `/inference_tokens/{id}`; `gen/src/prepare.ml` declares it as a
  string. Check its type against the API.
- **Metrics**: `Servers.get_metrics` and `Load_balancers.get_metrics`
  take their time range as strings; they have not been tried.
