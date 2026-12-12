(* checks/local with Hetzner_async. *)

open Async_kernel
open Common
module H = Hetzner_async

let step name f =
  Monitor.try_with ~extract_exn:true f >>| function
  | Ok s -> line name s
  | Error e -> ( match failure e with Some s -> line name s | None -> raise e)

let main () =
  let client = H.Client.from_env () in
  let wait a = H.wait ~backoff client a in
  step "list" (fun () -> H.all client (Hetzner_api.Ssh_keys.list ()) >>| names)
  >>= fun () ->
  step "limited" (fun () ->
      H.all
        (H.Client.with_ ~on_retry client)
        (Hetzner_api.Ssh_keys.list ~name:"limited" ())
      >>| names)
  >>= fun () ->
  step "busy" (fun () ->
      H.run (H.Client.with_ ~on_retry client) (create "busy") >>| created)
  >>= fun () ->
  step "taken" (fun () ->
      H.run (H.Client.with_ ~on_retry client) (create "taken") >>| created)
  >>= fun () ->
  step "poweron 1" (fun () ->
      H.run client (poweron 1L) >>= fun r -> wait r.action >>| action)
  >>= fun () ->
  step "poweron 2" (fun () ->
      H.run client (poweron 2L) >>= fun r -> wait r.action >>| action)
  >>= fun () ->
  step "storage box 7" (fun () ->
      H.run client (protect 7L) >>= fun r -> wait r.action >>| action)

let () = Async_unix.Thread_safe.block_on_async_exn main
