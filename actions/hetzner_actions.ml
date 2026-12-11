module A = Hetzner_api.Actions

type action = A.Action.t

exception Failed of action

let get (a : action) =
  if
    List.exists
      (fun (r : A.Action_resources_item.t) ->
        String.starts_with ~prefix:"storage_box" r.type_)
      a.resources
  then Hetzner_api.Storage_box_actions.get ~id:a.id ()
  else A.get ~id:a.id ()

let message (a : action) =
  Printf.sprintf "%s %Ld: %s%s" a.command a.id
    (A.Action_status.to_string a.status)
    (match a.error with
    | Some e -> Printf.sprintf ", %s: %s" e.code e.message
    | None -> "")

let finished (a : action) =
  match a.status with
  | Success -> Some a
  | Running -> None
  | Error | Other _ -> raise (Failed a)

let () =
  Printexc.register_printer (function
    | Failed a -> Some ("Hetzner action failed: " ^ message a)
    | _ -> None)
