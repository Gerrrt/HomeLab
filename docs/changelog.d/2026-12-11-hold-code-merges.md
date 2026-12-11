- **Code merged to `main` waits four hours before a host runs it, and pages.**
  ([ADR-0207](../adr/0207-hold-code-merges-before-a-host-runs-them.md)) Each
  converging host notes when it first sees a merge that changes anything a
  deploy runs, deploys everything below it, and applies it four hours later.
  `DeployCodeHeld` sends the wait to the phone at once. From a shell on the
  host, `make converge-release STACK=<stack>` applies it now and
  `make converge-freeze STACK=<stack> REASON=...` stops the host. Docs-only
  merges still land in minutes. `docs/security.md`'s row for the `oracle`
  gate now says it is installed. Refs Gerrrt/Lemmiwinks#427.
