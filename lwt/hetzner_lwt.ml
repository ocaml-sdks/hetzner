include Openapi_lwt.Make (Hetzner_api.Api)

let wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    (a : Hetzner_actions.action) =
  match Hetzner_actions.finished a with
  | Some a -> Lwt.return a
  | None ->
      poll ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
        (fun (r : Hetzner_api.Actions.Action_response.t) ->
          Hetzner_actions.finished r.action)
        (Hetzner_actions.get a)
  | exception e -> Lwt.fail e

let wait_all ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client
    actions =
  Lwt_list.map_s
    (wait ?timeout ?retry ?headers ?on_retry ?deadline ?backoff client)
    actions
