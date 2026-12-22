(lang dune 3.18)
(name hetzner-api)
(generate_opam_files true)
(license ISC)
(authors "Jérôme Vouillon")
(maintainers "Jérôme Vouillon <jerome.vouillon@gmail.com>")
(source (github ocaml-sdks/hetzner))
(documentation https://ocaml-sdks.github.io/hetzner/)
(maintenance_intent "(latest)")

(package
 (name hetzner-api)
 (synopsis "Bindings for Hetzner's Cloud API and Storage Box API, generated from Hetzner's OpenAPI specifications")
 (description "All of the operations of Hetzner's Cloud API (servers, volumes, networks, load balancers, firewalls, DNS zones, ...) and of its Hetzner API (Storage Boxes, inference tokens), one module per group (Hetzner_api.Servers, Hetzner_api.Server_actions, Hetzner_api.Storage_boxes, ...), with a type and a jsont codec for each schema. An operation describes a request and decodes its response, without I/O: run it with hetzner-api-lwt, hetzner-api-eio or hetzner-api-async.")
 (tags (hetzner cloud openapi))
 (depends (ocaml (>= 4.14)) dune (openapi-runtime (>= 0.1.0)) (jsont (>= 0.4.0)) (bytesrw (>= 0.1.0)) (ptime (>= 1.2.0))))

(package
 (name hetzner-api-lwt)
 (synopsis "Run Hetzner's API operations with Lwt, natively and in JavaScript")
 (description "openapi-lwt with Hetzner's base URLs, token, retry rules and pages, and the wait for actions. openapi-lwt is a dune virtual library: link one of openapi-lwt-curl, openapi-lwt-cohttp (native) or openapi-lwt-js (js_of_ocaml / wasm_of_ocaml).")
 (tags (hetzner cloud lwt))
 (depends (ocaml (>= 4.14)) dune (hetzner-api (= :version)) (openapi-runtime (>= 0.1.0)) (openapi-lwt (>= 0.1.0)) (lwt (>= 5.7.0))))

(package
 (name hetzner-api-eio)
 (synopsis "Run Hetzner's API operations with Eio")
 (description "openapi-eio (cohttp-eio, with TLS from tls-eio) with Hetzner's base URLs, token, retry rules and pages, and the wait for actions.")
 (tags (hetzner cloud eio))
 (depends (ocaml (>= 5.1)) dune (hetzner-api (= :version)) (openapi-runtime (>= 0.1.0)) (openapi-eio (>= 0.1.0)) (eio (>= 1.0))))

(package
 (name hetzner-api-async)
 (synopsis "Run Hetzner's API operations with Async")
 (description "openapi-async with Hetzner's base URLs, token, retry rules and pages, and the wait for actions. A program links openapi-async\'s backend too: openapi-async-curl, with libcurl.")
 (tags (hetzner cloud async))
 (depends (ocaml (>= 5.1)) dune (hetzner-api (= :version)) (openapi-runtime (>= 0.1.0)) (openapi-async (>= 0.1.0)) (async_kernel (>= v0.16))))
