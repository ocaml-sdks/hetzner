include Openapi_eio.Make (Hetzner_api.Api)

let wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    (a : Hetzner_actions.action) =
  match Hetzner_actions.finished a with
  | Some a -> a
  | None ->
      poll ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
        (fun (r : Hetzner_api.Actions.Action_response.t) ->
          Hetzner_actions.finished r.action)
        (Hetzner_actions.get a)

let wait_all ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    actions =
  List.map
    (wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client)
    actions
