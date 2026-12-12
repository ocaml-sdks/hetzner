open Async_kernel
include Openapi_async.Make (Hetzner_api.Api)

let wait ?deadline ?backoff client (a : Hetzner_actions.action) =
  match Hetzner_actions.finished a with
  | Some a -> return a
  | None ->
      poll ?deadline ?backoff client
        (fun (r : Hetzner_api.Actions.Action_response.t) ->
          Hetzner_actions.finished r.action)
        (Hetzner_actions.get a)

let wait_all ?deadline ?backoff client actions =
  Deferred.List.map ~how:`Sequential actions ~f:(wait ?deadline ?backoff client)
