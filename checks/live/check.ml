(* checks/live/check.exe [--server]: Hetzner's API, with the token in
   HCLOUD_TOKEN, through Hetzner_lwt and libcurl.

   It reads locations, server types, prices and Storage Boxes (the last
   on api.hetzner.com), then creates, changes and deletes an SSH key, a
   network and a firewall, which cost nothing. With --server, it also
   creates a server of type cx23 in nbg1, stops it and deletes it, which
   costs a few cents. Everything it creates is named ocaml-sdk-check-PID
   and labelled ocaml-sdk-check, and is deleted at the end, even after a
   failure; it reports what an earlier run left. Prints one line per
   step, and the number of failures. *)

module H = Hetzner_api
module L = Hetzner_lwt
open Lwt.Syntax

let failures = ref 0
let label = "ocaml-sdk-check"
let labels = Openapi_runtime.String_map.singleton label "1"
let name = Printf.sprintf "%s-%d" label (Unix.getpid ())

(* A public key whose private key was thrown away. *)
let public_key =
  "ssh-ed25519 \
   AAAAC3NzaC1lZDI1NTE5AAAAINsL4u/mNYwtX1rfNlb0B2D1wKk2wvEBt2LnvyaxvTnB \
   ocaml-sdk-check"

let some what = function
  | Some x -> x
  | None -> failwith ("no " ^ what ^ " in the answer")

let describe = function
  | L.Error e -> Format.asprintf "%a" Openapi_runner.pp_error e
  | Hetzner_actions.Failed a -> "action failed: " ^ Hetzner_actions.message a
  | e -> Printexc.to_string e

let step what f =
  Lwt.catch
    (fun () ->
      let+ s = f () in
      Printf.printf "ok    %s%s\n%!" what (if s = "" then "" else ": " ^ s);
      true)
    (fun e ->
      incr failures;
      Printf.printf "FAIL  %s: %s\n%!" what (describe e);
      Lwt.return false)

(* The deletions still to make, the last created first. *)
let cleanups : (string * (unit -> unit Lwt.t)) list ref = ref []
let on_cleanup what f = cleanups := (what, f) :: !cleanups

let cleanup () =
  Lwt_list.iter_s
    (fun (what, f) ->
      Lwt.map ignore
        (step ("delete " ^ what) (fun () -> Lwt.map (fun () -> "") (f ()))))
    (let l = !cleanups in
     cleanups := [];
     l)

let expect_status code f =
  Lwt.catch
    (fun () ->
      Lwt.bind (f ()) (fun _ ->
          Lwt.fail_with ("no error, " ^ code ^ " expected")))
    (function
      | L.Error (Status { code = Some c; _ }) when c = code -> Lwt.return code
      | e -> Lwt.fail e)

let reads client =
  let* _ =
    step "locations" (fun () ->
        let+ l = L.all client (H.Locations.list ()) in
        String.concat " "
          (List.map (fun (l : H.Locations.Location.t) -> l.name) l))
  in
  let* _ =
    step "server types" (fun () ->
        let+ l = L.all client (H.Server_types.list ()) in
        Printf.sprintf "%d types" (List.length l))
  in
  let* _ =
    step "pricing" (fun () ->
        let+ r = L.run client (H.Pricing.get ()) in
        r.pricing.currency)
  in
  let* _ =
    step "Storage Boxes (api.hetzner.com)" (fun () ->
        let+ l = L.all client (H.Storage_boxes.list ()) in
        Printf.sprintf "%d boxes" (List.length l))
  in
  step "leftovers of earlier runs" (fun () ->
      let selector = label in
      let* k = L.all client (H.Ssh_keys.list ~label_selector:selector ()) in
      let* n = L.all client (H.Networks.list ~label_selector:selector ()) in
      let* f = L.all client (H.Firewalls.list ~label_selector:selector ()) in
      let+ s = L.all client (H.Servers.list ~label_selector:selector ()) in
      Printf.sprintf "%d SSH keys, %d networks, %d firewalls, %d servers"
        (List.length k) (List.length n) (List.length f) (List.length s))

let ssh_key client =
  let created = ref None in
  let* _ =
    step "create an SSH key" (fun () ->
        let+ r =
          L.run client
            (H.Ssh_keys.create
               ~body:(H.Ssh_keys.Create_body.make ~name ~public_key ~labels ())
               ())
        in
        let id = r.ssh_key.id in
        created := Some id;
        on_cleanup "the SSH key" (fun () ->
            L.run client (H.Ssh_keys.delete ~id ()));
        r.ssh_key.fingerprint)
  in
  match !created with
  | None -> Lwt.return None
  | Some id ->
      let* _ =
        step "rename it" (fun () ->
            let+ r =
              L.run client
                (H.Ssh_keys.update ~id
                   ~body:
                     (H.Ssh_keys.Update_body.make ~name:(name ^ "-renamed") ())
                   ())
            in
            r.ssh_key.name)
      in
      let* _ =
        step "find it by name" (fun () ->
            let+ l =
              L.all client (H.Ssh_keys.list ~name:(name ^ "-renamed") ())
            in
            if List.exists (fun (k : H.Ssh_keys.Ssh_key.t) -> k.id = id) l then
              "found"
            else failwith "not found")
      in
      let* _ =
        step "the same key again is a uniqueness_error, not retried" (fun () ->
            expect_status "uniqueness_error" (fun () ->
                L.run client
                  (H.Ssh_keys.create
                     ~body:
                       (H.Ssh_keys.Create_body.make ~name:(name ^ "-2")
                          ~public_key ())
                     ())))
      in
      Lwt.return (Some id)

let network client =
  step "create, rename and delete a network" (fun () ->
      let* r =
        L.run client
          (H.Networks.create
             ~body:
               (H.Networks.Create_body.make ~name ~ip_range:"10.123.0.0/16"
                  ~labels ())
             ())
      in
      let id = (some "network" r.network).id in
      on_cleanup "the network" (fun () ->
          L.run client (H.Networks.delete ~id ()));
      let* r =
        L.run client
          (H.Networks.update ~id
             ~body:(H.Networks.Update_body.make ~name:(name ^ "-renamed") ())
             ())
      in
      let* () = L.run client (H.Networks.delete ~id ()) in
      cleanups := List.filter (fun (w, _) -> w <> "the network") !cleanups;
      let n = some "network" r.network in
      Lwt.return (n.name ^ ", " ^ n.ip_range))

let firewall client =
  step "create a firewall, set its rules and wait, delete it" (fun () ->
      let* r =
        L.run client
          (H.Firewalls.create
             ~body:(H.Firewalls.Create_body.make ~name ~labels ())
             ())
      in
      let id = (some "firewall" r.firewall).id in
      on_cleanup "the firewall" (fun () ->
          L.run client (H.Firewalls.delete ~id ()));
      let rule =
        H.Firewalls.Rule.make ~direction:In ~protocol:Tcp ~port:"22"
          ~source_ips:[ "0.0.0.0/0"; "::/0" ] ()
      in
      let* r =
        L.run client
          (H.Firewall_actions.set_rules ~id
             ~body:(H.Firewall_actions.Set_rules_body.make ~rules:[ rule ] ())
             ())
      in
      let* actions = L.wait_all ~deadline:120. client r.actions in
      let* () = L.run client (H.Firewalls.delete ~id ()) in
      cleanups := List.filter (fun (w, _) -> w <> "the firewall") !cleanups;
      Lwt.return (Printf.sprintf "%d actions ended" (List.length actions)))

let server client key =
  step "create a server, wait, stop it, delete it" (fun () ->
      let body =
        H.Servers.Create_body.make ~name ~server_type:"cx23"
          ~image:"ubuntu-24.04" ~location:"nbg1" ~labels
          ?ssh_keys:(Option.map (fun id -> [ Int64.to_string id ]) key)
          ()
      in
      let* r = L.run client (H.Servers.create ~body ()) in
      let id = r.server.id in
      on_cleanup "the server" (fun () ->
          let* d = L.run client (H.Servers.delete ~id ()) in
          Lwt.map ignore
            (L.wait_all ~deadline:300. client (Option.to_list d.action)));
      let* _ = L.wait_all ~deadline:300. client (r.action :: r.next_actions) in
      let* s = L.run client (H.Servers.get ~id ()) in
      let status =
        match s.server with
        | Some s -> H.Servers.Server_status.to_string s.status
        | None -> "?"
      in
      let* a = L.run client (H.Server_actions.poweroff ~id ()) in
      let* _ = L.wait ~deadline:300. client a.action in
      let* d = L.run client (H.Servers.delete ~id ()) in
      let* _ = L.wait_all ~deadline:300. client (Option.to_list d.action) in
      cleanups := List.filter (fun (w, _) -> w <> "the server") !cleanups;
      Lwt.return ("was " ^ status ^ ", stopped and deleted"))

let main with_server =
  let client = L.Client.from_env () in
  Lwt.finalize
    (fun () ->
      let* _ = reads client in
      let* key = ssh_key client in
      let* _ = network client in
      let* _ = firewall client in
      if with_server then Lwt.map ignore (server client key)
      else Lwt.return_unit)
    cleanup

let () =
  let with_server = Array.exists (( = ) "--server") Sys.argv in
  Lwt_main.run (main with_server);
  Printf.printf "%d failure(s)\n" !failures;
  if !failures > 0 then exit 1
