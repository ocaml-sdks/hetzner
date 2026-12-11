(* What checks/local's runners share: the operations, and how their
   answers are printed. *)

open Hetzner_api

(* The stand-in answers at once: poll it every 50 ms. *)
let backoff =
  Openapi_runner.Poll.{ initial = 0.05; multiplier = 1.; max_delay = 0.05 }

let names (keys : Ssh_keys.Ssh_key.t list) =
  String.concat " " (List.map (fun (k : Ssh_keys.Ssh_key.t) -> k.name) keys)

let create name =
  Ssh_keys.create
    ~body:(Ssh_keys.Create_body.make ~name ~public_key:"ssh-ed25519 AAAA" ())
    ()

let created (r : Ssh_keys.Create_response.t) = "created " ^ r.ssh_key.name
let poweron id = Server_actions.poweron ~id ()

let protect id =
  Storage_box_actions.change_protection ~id
    ~body:(Storage_box_actions.Change_protection_body.make ~delete:true ())
    ()

let action (a : Hetzner_actions.action) =
  Printf.sprintf "action %Ld: %s" a.id
    (Actions.Action_status.to_string a.status)

let line name s = print_endline (name ^ ": " ^ s)

let on_retry ~attempt ~delay:_ e =
  Format.printf "  retry %d after %a@." attempt Openapi_runner.pp_error e

let failure = function
  | Hetzner_actions.Failed a -> Some ("failed: " ^ Hetzner_actions.message a)
  | Openapi_runner.Error e ->
      Some (Format.asprintf "error: %a" Openapi_runner.pp_error e)
  | _ -> None
