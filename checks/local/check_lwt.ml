(* checks/local with Hetzner_lwt and libcurl. *)

open Common
module H = Hetzner_lwt

let step name f =
  Lwt.catch
    (fun () -> Lwt.map (line name) (f ()))
    (fun e ->
      match failure e with
      | Some s -> Lwt.return (line name s)
      | None -> Lwt.fail e)

let () =
  let client = H.Client.from_env () in
  let wait a = H.wait ~backoff client a in
  Lwt_main.run
    (let open Lwt.Syntax in
     let* () =
       step "list" (fun () ->
           Lwt.map names (H.all client (Hetzner_api.Ssh_keys.list ())))
     in
     let* () =
       step "limited" (fun () ->
           Lwt.map names
             (H.all
                (H.Client.with_ ~on_retry client)
                (Hetzner_api.Ssh_keys.list ~name:"limited" ())))
     in
     let* () =
       step "busy" (fun () ->
           Lwt.map created
             (H.run (H.Client.with_ ~on_retry client) (create "busy")))
     in
     let* () =
       step "taken" (fun () ->
           Lwt.map created
             (H.run (H.Client.with_ ~on_retry client) (create "taken")))
     in
     let* () =
       step "poweron 1" (fun () ->
           Lwt.bind
             (H.run client (poweron 1L))
             (fun r -> Lwt.map action (wait r.action)))
     in
     let* () =
       step "poweron 2" (fun () ->
           Lwt.bind
             (H.run client (poweron 2L))
             (fun r -> Lwt.map action (wait r.action)))
     in
     step "storage box 7" (fun () ->
         Lwt.bind
           (H.run client (protect 7L))
           (fun r -> Lwt.map action (wait r.action))))
