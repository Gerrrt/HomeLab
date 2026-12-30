- **Velociraptor's first admin password is no longer in its container's
  environment.** The Docker socket proxy answers `GET /containers/<id>/json`,
  which returns a container's whole environment, and the `soc` stack passed
  `VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD` as a variable. So `soc-alloy`, the
  proxy's one client, could read a password it had no use for. The endpoint was
  tested on `odin` against the Wazuh dashboard's container, whose environment
  came back with no credential in it; Velociraptor's was read from
  `compose.yaml`, not live. The password is now a Docker secret, written by
  `render-config.sh` and read by `stacks/soc/velociraptor/entrypoint.sh` on a
  first start only. The wrapper is needed because the image takes only the
  variable, and without it creates `admin` with the password `password`; a
  first start with no secret now stops instead. `scratch` changed with it.
  Alloy still holds its own two secrets as variables. `odin` has this only
  after its next `make up STACK=soc`.
