(** Hetzner's actions, without I/O.

    A request that changes something, such as creating a server or
    attaching a volume, returns an action: a task that Hetzner runs in the
    background, [running] until it ends in [success] or [error]. The
    runners' [wait] reads the action again until it ends, with what this
    module provides. A program that sends its requests itself can use it
    too. *)

type action = Hetzner_api.Actions.Action.t

exception Failed of action
(** An action that ended in [error], with its error's code and message
    ([action.error]). *)

val get : action -> Hetzner_api.Actions.Action_response.t Openapi_runtime.op
(** [get a] reads the action [a] again: [GET /storage_boxes/actions/{id}]
    for an action on a Storage Box, its snapshots or its subaccounts,
    which the Hetzner API ([api.hetzner.com]) runs, and
    [GET /actions/{id}] for the other ones, which the Cloud API runs. *)

val finished : action -> action option
(** [finished a] is [Some a] if [a] ended in [success], [None] if it is
    still [running]. Raises {!Failed} if it ended in [error], or in a
    status that was not known when these bindings were generated. *)

val message : action -> string
(** [message a] says what the action was and how it ended, for an error
    message: [create_server 42: error, action_failed: ...]. *)
