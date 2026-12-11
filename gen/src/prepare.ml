(* Hetzner's two specifications, made one that openapi-gen generates a
   library from:

   - merged: the Cloud API's (api.hetzner.cloud) and the Hetzner API's
     (api.hetzner.com, Storage Boxes and inference tokens), whose
     operations carry their own server;
   - with shared schemas: Hetzner's specifications define almost every
     schema inline, so that a server from [list] and one from [get] would
     be types of their own. A schema that comes back in several places
     becomes a component, named after the member that holds it in
     responses ([server], [servers] -> [Server]), or else after its title
     ([Action], [ListMeta]), when all its uses are the same schema but
     for their documentation;
   - with [int]s for page numbers and sizes, which Hetzner writes as
     int64s, like every other integer. *)

type json = Yojson.Safe.t

let member k = function `Assoc l -> List.assoc_opt k l | _ -> None
let str k j = match member k j with Some (`String s) -> Some s | _ -> None

(* What tells two uses of a schema apart beyond their documentation. *)
let doc_keys =
  [
    "description";
    "example";
    "examples";
    "title";
    "x-summary";
    "deprecated";
    "externalDocs";
  ]

let rec strip : json -> json = function
  | `Assoc kv ->
      `Assoc
        (List.sort compare
           (List.filter_map
              (fun (k, v) ->
                if List.mem k doc_keys then None else Some (k, strip v))
              kv))
  | `List l -> `List (List.map strip l)
  | j -> j

let key j = Yojson.Safe.to_string (strip j)

(* A schema whose type is a type or null ([["object", "null"]], as
   Hetzner writes the members that may be null): the schema without the
   null. *)
let non_null (j : json) =
  match j with
  | `Assoc kv -> (
      match List.assoc_opt "type" kv with
      | Some (`List l) when List.mem (`String "null") l -> (
          match List.filter (fun t -> t <> `String "null") l with
          | [ t ] ->
              Some
                (`Assoc
                   (List.map
                      (fun (k, v) -> if k = "type" then (k, t) else (k, v))
                      kv))
          | _ -> None)
      | _ -> None)
  | _ -> None

(* The schema that [j] is, null aside. *)
let base j = Option.value (non_null j) ~default:j

(* A schema worth a name: an object with members, an enum, or a union. *)
let structured j =
  match j with
  | `Assoc _ ->
      List.exists
        (fun k -> member k j <> None)
        [ "properties"; "enum"; "oneOf"; "anyOf"; "allOf" ]
  | _ -> false

(* [server_type] -> [ServerType], [Primary Zone] -> [PrimaryZone]. *)
let camel s =
  String.split_on_char '_' s
  |> List.concat_map (String.split_on_char ' ')
  |> List.map String.capitalize_ascii
  |> String.concat ""

(* The member of one item of a list: [servers] -> [server]. *)
let singular k =
  let ends s = String.ends_with ~suffix:s k in
  let cut n = String.sub k 0 (String.length k - n) in
  if ends "ies" then cut 3 ^ "y"
  else if ends "xes" || ends "sses" then cut 2
  else if ends "s" then cut 1
  else k

(* The schemas of the JSON responses of every operation. *)
let response_schemas spec =
  match member "paths" spec with
  | Some (`Assoc paths) ->
      List.concat_map
        (fun (_, item) ->
          match item with
          | `Assoc ops ->
              List.concat_map
                (fun (_, op) ->
                  match member "responses" op with
                  | Some (`Assoc rs) ->
                      List.filter_map
                        (fun (_, r) ->
                          Option.bind
                            (Option.bind (member "content" r)
                               (member "application/json"))
                            (member "schema"))
                        rs
                  | _ -> [])
                ops
          | _ -> [])
        paths
  | _ -> []

(* Names, with the schemas they would name: the members of responses
   first, then titles. *)
let candidates spec =
  let by_member =
    List.concat_map
      (fun s ->
        match member "properties" s with
        | Some (`Assoc props) ->
            List.filter_map
              (fun (k, v) ->
                if k = "meta" then None
                else if structured v then Some (camel k, base v)
                else
                  match (str "type" v, member "items" v) with
                  | Some "array", Some items when structured items ->
                      Some (camel (singular k), base items)
                  | _ -> None)
              props
        | _ -> [])
      (response_schemas spec)
  in
  let by_title = ref [] in
  let rec walk j =
    (match j with
    | `Assoc _ when structured j && non_null j = None ->
        Option.iter
          (fun t -> by_title := (camel t, j) :: !by_title)
          (str "title" j)
    | _ -> ());
    match j with
    | `Assoc kv -> List.iter (fun (_, v) -> walk v) kv
    | `List l -> List.iter walk l
    | _ -> ()
  in
  walk (Option.value (member "paths" spec) ~default:`Null);
  by_member @ List.rev !by_title

(* The schemas to share: for each name, the schema most of its uses are
   (the first one met on a tie), and each schema under one name, the first
   it got. A schema with one use stays where it is. *)
(* The request bodies' schemas. *)
let request_bodies spec =
  let values = function Some (`Assoc l) -> List.map snd l | _ -> [] in
  List.concat_map
    (fun item ->
      List.concat_map
        (fun op ->
          List.filter_map
            (fun c -> member "schema" c)
            (values (Option.bind (member "requestBody" op) (member "content"))))
        (values (Some item)))
    (values (member "paths" spec))

let shared spec =
  (* A request body is not shared: only [make] builds it, and the name of
     its operation's body (Update_body) says more than the name of the
     first operation that has it (Update_certificate_request). *)
  let bodies = Hashtbl.create 64 in
  List.iter
    (fun b -> Hashtbl.replace bodies (key (base b)) ())
    (request_bodies spec);
  let uses = Hashtbl.create 256 in
  let rec count j =
    (match j with
    | `Assoc _ when structured j ->
        let k = key (base j) in
        Hashtbl.replace uses k
          (1 + Option.value (Hashtbl.find_opt uses k) ~default:0)
    | _ -> ());
    match j with
    | `Assoc kv -> List.iter (fun (_, v) -> count v) kv
    | `List l -> List.iter count l
    | _ -> ()
  in
  count (Option.value (member "paths" spec) ~default:`Null);
  let names = Hashtbl.create 64 and order = ref [] in
  List.iter
    (fun (name, s) ->
      let k = key s in
      match Hashtbl.find_opt names name with
      | None ->
          order := name :: !order;
          Hashtbl.replace names name [ (k, s, ref 1) ]
      | Some l -> (
          match List.find_opt (fun (k', _, _) -> k' = k) l with
          | Some (_, _, n) -> incr n
          | None -> Hashtbl.replace names name (l @ [ (k, s, ref 1) ])))
    (candidates spec);
  let by_key = Hashtbl.create 64 in
  List.iter
    (fun name ->
      let l = Hashtbl.find names name in
      let k, s, _ =
        List.fold_left
          (fun ((_, _, n) as best) ((_, _, m) as c) ->
            if !m > !n then c else best)
          (List.hd l) l
      in
      if
        (not (Hashtbl.mem by_key k))
        && (not (Hashtbl.mem bodies k))
        && Option.value (Hashtbl.find_opt uses k) ~default:0 > 1
      then Hashtbl.replace by_key k (name, s))
    (List.rev !order);
  by_key

let ref_to name = `Assoc [ ("$ref", `String ("#/components/schemas/" ^ name)) ]

(* [j] with each shared schema in it a reference, keeping the
   description of the use; [j] itself too, unless [root]. A shared schema
   or null is [anyOf] the reference and null. *)
let rec replace by_key ?(root = false) (j : json) : json =
  match j with
  | `Assoc kv -> (
      let found =
        if root || not (structured j) then None
        else Hashtbl.find_opt by_key (key (base j))
      in
      match found with
      | Some (name, _) when non_null j <> None -> (
          let any =
            `Assoc
              [
                ( "anyOf",
                  `List [ ref_to name; `Assoc [ ("type", `String "null") ] ] );
              ]
          in
          match (any, str "description" j) with
          | `Assoc kv, Some d -> `Assoc (kv @ [ ("description", `String d) ])
          | a, _ -> a)
      | Some (name, _) -> (
          match str "description" j with
          | Some d ->
              `Assoc
                [
                  ("$ref", `String ("#/components/schemas/" ^ name));
                  ("description", `String d);
                ]
          | None -> ref_to name)
      | None -> `Assoc (List.map (fun (k, v) -> (k, replace by_key v)) kv))
  | `List l -> `List (List.map (replace by_key) l)
  | j -> j

(* Page numbers and sizes: no int64 format, so that they are [int]s. *)
let rec small_pages (j : json) : json =
  let small =
    [
      "page";
      "per_page";
      "previous_page";
      "next_page";
      "last_page";
      "total_entries";
    ]
  in
  match j with
  | `Assoc kv ->
      let kv =
        if
          List.mem_assoc "in" kv
          && List.mem (Option.value (str "name" j) ~default:"") small
        then
          List.map
            (fun (k, v) -> if k = "schema" then (k, drop_format v) else (k, v))
            kv
        else kv
      in
      let kv =
        List.map
          (fun (k, v) ->
            match (k, v) with
            | "properties", `Assoc props ->
                ( k,
                  `Assoc
                    (List.map
                       (fun (p, s) ->
                         if List.mem p small then (p, drop_format s)
                         else (p, small_pages s))
                       props) )
            | _ -> (k, small_pages v))
          kv
      in
      `Assoc kv
  | `List l -> `List (List.map small_pages l)
  | j -> j

and drop_format = function
  | `Assoc kv -> `Assoc (List.filter (fun (k, _) -> k <> "format") kv)
  | j -> j

(* The path parameters that an operation of [spec] does not declare,
   declared: Hetzner's specification forgets [id] in
   [/inference_tokens/{id}], whose type it does not say (its tokens have
   no [id] member), so a string, which takes any id. *)
let declare_path_parameters spec =
  let names path =
    String.split_on_char '/' path
    |> List.filter_map (fun seg ->
        let n = String.length seg in
        if n > 2 && seg.[0] = '{' && seg.[n - 1] = '}' then
          Some (String.sub seg 1 (n - 2))
        else None)
  in
  let declared params =
    List.filter_map
      (fun p -> if str "in" p = Some "path" then str "name" p else None)
      params
  in
  let list = function Some (`List l) -> l | _ -> [] in
  match member "paths" spec with
  | Some (`Assoc paths) -> (
      let paths =
        List.map
          (fun (path, item) ->
            let common = list (member "parameters" item) in
            match item with
            | `Assoc ops ->
                ( path,
                  `Assoc
                    (List.map
                       (fun (m, op) ->
                         match op with
                         | `Assoc o when m <> "parameters" ->
                             let have =
                               declared (common @ list (member "parameters" op))
                             in
                             let missing =
                               List.filter
                                 (fun n -> not (List.mem n have))
                                 (names path)
                             in
                             if missing = [] then (m, op)
                             else
                               let added =
                                 List.map
                                   (fun n ->
                                     `Assoc
                                       [
                                         ("name", `String n);
                                         ("in", `String "path");
                                         ("required", `Bool true);
                                         ( "schema",
                                           `Assoc [ ("type", `String "string") ]
                                         );
                                       ])
                                   missing
                               in
                               let params =
                                 list (member "parameters" op) @ added
                               in
                               ( m,
                                 `Assoc
                                   (List.filter
                                      (fun (k, _) -> k <> "parameters")
                                      o
                                   @ [ ("parameters", `List params) ]) )
                         | _ -> (m, op))
                       ops) )
            | _ -> (path, item))
          paths
      in
      match spec with
      | `Assoc kv ->
          `Assoc
            (List.map
               (fun (k, v) -> if k = "paths" then (k, `Assoc paths) else (k, v))
               kv)
      | j -> j)
  | _ -> spec

(* The operations of [spec], each with the specification's server. *)
let with_servers spec =
  let servers = Option.value (member "servers" spec) ~default:(`List []) in
  match member "paths" spec with
  | Some (`Assoc paths) ->
      `Assoc
        (List.map
           (fun (p, item) ->
             match item with
             | `Assoc ops ->
                 ( p,
                   `Assoc
                     (List.map
                        (fun (m, op) ->
                          match op with
                          | `Assoc o ->
                              (m, `Assoc (o @ [ ("servers", servers) ]))
                          | _ -> (m, op))
                        ops) )
             | _ -> (p, item))
           paths)
  | _ -> `Assoc []

let assoc k j = match member k j with Some (`Assoc l) -> l | _ -> []

(* [merge cloud hetzner]: Cloud's specification, with the Hetzner API's
   operations (each with its server), components and tags added. *)
let merge cloud hetzner =
  let replace_member k v = function
    | `Assoc kv ->
        `Assoc
          (List.map (fun (k', v') -> if k' = k then (k', v) else (k', v')) kv)
    | j -> j
  in
  let components =
    `Assoc
      [
        ( "schemas",
          `Assoc
            (assoc "schemas"
               (Option.value (member "components" cloud) ~default:`Null)
            @ assoc "schemas"
                (Option.value (member "components" hetzner) ~default:`Null)) );
        ( "securitySchemes",
          `Assoc
            (assoc "securitySchemes"
               (Option.value (member "components" cloud) ~default:`Null)) );
      ]
  in
  let tags =
    match (member "tags" cloud, member "tags" hetzner) with
    | Some (`List a), Some (`List b) -> `List (a @ b)
    | Some t, _ -> t
    | None, t -> Option.value t ~default:(`List [])
  in
  cloud
  |> replace_member "paths"
       (`Assoc
          (assoc "paths" cloud
          @ match with_servers hetzner with `Assoc l -> l | _ -> []))
  |> replace_member "components" components
  |> replace_member "tags" tags

(* The specification to generate from. *)
let run ~cloud ~hetzner =
  let spec = small_pages (merge cloud (declare_path_parameters hetzner)) in
  let by_key = shared spec in
  let added =
    Hashtbl.fold
      (fun _ (name, s) acc -> (name, replace by_key ~root:true s) :: acc)
      by_key []
    |> List.sort (fun (a, _) (b, _) -> compare a b)
  in
  let components =
    Option.value (member "components" spec) ~default:(`Assoc [])
  in
  let schemas = assoc "schemas" components in
  List.iter
    (fun (n, _) ->
      if List.mem_assoc n schemas then
        failwith ("Prepare: a component already named " ^ n))
    added;
  let components =
    match components with
    | `Assoc kv ->
        `Assoc
          (List.map
             (fun (k, v) ->
               if k = "schemas" then
                 ( k,
                   `Assoc
                     (List.map (fun (n, s) -> (n, replace by_key s)) schemas
                     @ added) )
               else (k, v))
             kv)
    | j -> j
  in
  match spec with
  | `Assoc kv ->
      `Assoc
        (List.map
           (fun (k, v) ->
             match k with
             | "paths" -> (k, replace by_key v)
             | "components" -> (k, components)
             | _ -> (k, v))
           kv)
  | j -> j
