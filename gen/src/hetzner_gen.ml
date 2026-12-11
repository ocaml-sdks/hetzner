(* hetzner-gen CLOUD_SPEC HETZNER_SPEC OUTDIR: the library hetzner_api,
   Hetzner's Cloud API (api.hetzner.cloud) and Hetzner API
   (api.hetzner.com: Storage Boxes, inference tokens), from their OpenAPI
   specifications (gen/spec), made one by Prepare. *)

open Openapi_gen

let str k = function
  | `Assoc kv -> (
      match List.assoc_opt k kv with Some (`String s) -> Some s | _ -> None)
  | _ -> None

(* Function names. Hetzner's operationIds name the resource
   (poweron_server, list_storage_box_subaccounts), which the group already
   says (Server_actions, Storage_box_subaccounts): the name is the
   operationId without it (poweron, list). In a group of actions, the four
   ways of reading actions are list and get (any action on such resources,
   /servers/actions), list_for_server and get_for_server (the actions of
   one, /servers/{id}/actions). *)
let method_name ~group ~path ~methods:_ o =
  let words s =
    List.filter (( <> ) "")
      (String.split_on_char '_' (String.lowercase_ascii s))
  in
  let singular w =
    let n = String.length w in
    if n > 3 && String.ends_with ~suffix:"xes" w then String.sub w 0 (n - 2)
    else if n > 1 && w.[n - 1] = 's' then String.sub w 0 (n - 1)
    else w
  in
  let plural w = if String.ends_with ~suffix:"x" w then w ^ "es" else w ^ "s" in
  let gw = words (String.map (fun c -> if c = ' ' then '_' else c) group) in
  let is_actions =
    match List.rev gw with "actions" :: _ :: _ -> true | _ -> false
  in
  let resource = if is_actions then List.rev (List.tl (List.rev gw)) else gw in
  let resource =
    match List.rev resource with
    | w :: r -> List.rev (singular w :: r)
    | [] -> []
  in
  let last_plural =
    match List.rev resource with w :: r -> List.rev (plural w :: r) | [] -> []
  in
  let variants =
    [
      last_plural;
      resource;
      [ String.concat "" last_plural ];
      [ String.concat "" resource ];
    ]
  in
  let rec prefix p l =
    match (p, l) with
    | [], _ -> Some l
    | x :: p', y :: l' when x = y -> prefix p' l'
    | _ -> None
  in
  let rec drop ws =
    match ws with
    | [] -> None
    | w :: rest -> (
        match
          List.find_map
            (fun v -> Option.map (fun r -> (v, r)) (prefix v ws))
            variants
        with
        | Some (v, r) -> Some (v, r)
        | None -> Option.map (fun (v, r) -> (v, w :: r)) (drop rest))
  in
  let segs = List.filter (( <> ) "") (String.split_on_char '/' path) in
  let is_param s = String.length s > 0 && s.[0] = '{' in
  let res = String.concat "_" resource in
  match (is_actions, List.rev segs, str "operationId" o) with
  | true, "actions" :: p :: _, _ when is_param p -> Some ("list_for_" ^ res)
  | true, p :: "actions" :: q :: _, _ when is_param p && is_param q ->
      Some ("get_for_" ^ res)
  | true, "actions" :: _, _ -> Some "list"
  | true, p :: "actions" :: _, _ when is_param p -> Some "get"
  | _, _, None -> None
  | _, last :: _, Some id -> (
      match drop (words id) with
      | Some (v, [ "get" ]) when v <> resource && not (is_param last) ->
          Some "list"
      | Some (_, (_ :: _ as r)) -> Some (String.concat "_" r)
      | _ -> Some id)
  | _, [], Some id -> Some id

let profile =
  {
    Profile.default with
    api = "Hetzner's API";
    spec = "Hetzner's OpenAPI specifications";
    generator = "hetzner-gen";
    method_name;
    (* HCLOUD_TOKEN, as Hetzner's hcloud tool reads it. *)
    env = Some "HCLOUD";
    credentials = Some [ ("HCLOUD_TOKEN", Bearer) ];
    (* Lists are {servers, meta: {pagination: {next_page}}}, the items in
       a member named after them. *)
    pages =
      [
        {
          items = "";
          any_items = true;
          next = "next_page";
          next_in = [ "meta"; "pagination" ];
          more = None;
          param = "page";
          backward = None;
          in_last_item = false;
          next_url = false;
        };
      ];
    (* A 409 whose code is conflict ("please retry"), not one whose code
       is uniqueness_error. A rate limit with the backoff: Hetzner's
       RateLimit-Reset is when the whole hour's requests are back, but a
       request comes back every second, so its RateLimit-* headers are
       not read. *)
    retry_rules =
      Some
        "{ Retry.default_rules with classify = Retry.retry_error_codes [ \
         \"conflict\" ] (fun ~now ~status ~headers body -> Retry.classify \
         ~conflict:false ~now ~status ~headers:(List.filter (fun (k, _) -> not \
         (String.starts_with ~prefix:\"ratelimit-\" (String.lowercase_ascii \
         k))) headers) body) }";
  }

let rec mkdir_p d =
  if not (Sys.file_exists d) then (
    mkdir_p (Filename.dirname d);
    Sys.mkdir d 0o755)

let () =
  match Sys.argv with
  | [| _; cloud; hetzner; outdir |] ->
      let spec =
        Prepare.run
          ~cloud:(Yojson.Safe.from_file cloud)
          ~hetzner:(Yojson.Safe.from_file hetzner)
      in
      let spec = Library.prepare spec in
      let r =
        Library.generate ~public_name:"hetzner-api" ~profile ~spec
          ~library:"hetzner_api" ()
      in
      mkdir_p outdir;
      List.iter
        (fun (f, s) ->
          Out_channel.with_open_bin (Filename.concat outdir f) (fun oc ->
              output_string oc s))
        r.files;
      List.iter
        (fun (f, (s : Normalise.skipped)) ->
          Printf.printf "  skipped %s.%s (%s %s): %s\n" f s.sk_fn s.sk_meth
            s.sk_path s.reason)
        r.skipped;
      Printf.printf
        "%d groups, %d operations (%d skipped), %d schemas in %d units\n"
        r.groups r.operations (List.length r.skipped) r.schemas r.units;
      if r.skipped <> [] then exit 1
  | _ ->
      prerr_endline "usage: hetzner-gen CLOUD_SPEC HETZNER_SPEC OUTDIR";
      exit 2
