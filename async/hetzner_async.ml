open Async_kernel
include Openapi_async.Make (Hetzner_api.Api)

let wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    (a : Hetzner_actions.action) =
  match Hetzner_actions.finished a with
  | Some a -> return a
  | None ->
      poll ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
        (fun (r : Hetzner_api.Actions.Action_response.t) ->
          Hetzner_actions.finished r.action)
        (Hetzner_actions.get a)

let wait_all ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    actions =
  Deferred.List.map ~how:`Sequential actions
    ~f:(wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client)
