(* checks/local with Hetzner_eio. *)

open Common
module H = Hetzner_eio

let step name f =
  match f () with
  | s -> line name s
  | exception e -> (
      match failure e with Some s -> line name s | None -> raise e)

let () =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let conn =
    Openapi_eio.make ~sw ~net:(Eio.Stdenv.net env) ~clock:(Eio.Stdenv.clock env)
      ()
  in
  let client = H.Client.from_env conn in
  let wait a = H.wait ~backoff client a in
  step "list" (fun () -> names (H.all client (Hetzner_api.Ssh_keys.list ())));
  step "limited" (fun () ->
      names
        (H.all
           (H.Client.with_ ~on_retry client)
           (Hetzner_api.Ssh_keys.list ~name:"limited" ())));
  step "busy" (fun () ->
      created (H.run (H.Client.with_ ~on_retry client) (create "busy")));
  step "taken" (fun () ->
      created (H.run (H.Client.with_ ~on_retry client) (create "taken")));
  step "poweron 1" (fun () -> action (wait (H.run client (poweron 1L)).action));
  step "poweron 2" (fun () -> action (wait (H.run client (poweron 2L)).action));
  step "storage box 7" (fun () ->
      action (wait (H.run client (protect 7L)).action))
