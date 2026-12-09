(** Send Hetzner's API operations with Lwt.

    This is the runner of [Openapi_lwt], made for Hetzner's API
    ({!Hetzner_api.Api}): its functions return Lwt promises, and
    [Openapi_lwt.S] documents them. The API's settings come with it: the
    base URL [https://api.hetzner.cloud/v1] (the operations of Storage
    Boxes and inference tokens carry their own,
    [https://api.hetzner.com/v1]), the token as a bearer token, Hetzner's
    pages, and retries as Hetzner asks: after a [409] whose code is
    [conflict], and after a rate limit, with backoff, since a request
    comes back every second.
    {!Client.from_env} reads a token in [HCLOUD_TOKEN], as Hetzner's
    [hcloud] tool does, and a base URL in [HCLOUD_BASE_URL], which then
    takes every operation, a mock server's for example; [HCLOUD_LOG=debug]
    logs every request on stderr.

    The program links one backend: [openapi-lwt-curl] or
    [openapi-lwt-cohttp] natively, or [openapi-lwt-js], which uses
    [fetch], when compiled with js_of_ocaml or wasm_of_ocaml. *)

include Openapi_lwt.S

(** {1 Actions} *)

val wait :
  ?timeout:float ->
  ?retry:Openapi_runner.Retry.t ->
  ?headers:(string * string) list ->
  ?on_retry:(attempt:int -> delay:float -> Openapi_runner.error -> unit) ->
  ?deadline:float ->
  ?backoff:Openapi_runner.Poll.backoff ->
  Client.t ->
  Hetzner_actions.action ->
  Hetzner_actions.action Lwt.t
(** [wait client a] waits for the action [a] to end, as [poll] waits for
    a job: it reads the action again ({!Hetzner_actions.get}) until it is
    no longer [running], and gives it as it ended. It returns at once if
    [a] has already ended. It fails with {!Hetzner_actions.Failed} if the
    action ended in [error], and with [Poll_timeout] if [deadline]
    seconds pass first; its other arguments are [poll]'s. *)

val wait_all :
  ?timeout:float ->
  ?retry:Openapi_runner.Retry.t ->
  ?headers:(string * string) list ->
  ?on_retry:(attempt:int -> delay:float -> Openapi_runner.error -> unit) ->
  ?deadline:float ->
  ?backoff:Openapi_runner.Poll.backoff ->
  Client.t ->
  Hetzner_actions.action list ->
  Hetzner_actions.action list Lwt.t
(** [wait_all client actions] waits for each action in turn, as {!wait}
    does, such as a new server's [action] and its [next_actions]. The
    deadline applies to each one. *)
