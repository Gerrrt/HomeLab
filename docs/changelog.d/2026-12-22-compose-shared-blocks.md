- **A change to one copy of the socket proxy or Alloy now fails until it is in
  all of them.** `check_shared_blocks.py` reads every `stacks/*/compose.yaml`
  as well as the scripts, and the settings the copies share sit between
  `# shared-block:` markers: the proxy's and Alloy's in all six stacks, and
  the 1024 MiB limit in the four that ship to `alexander`. Markers rather than
  compose's `extends`, because `check_compose_health.py` and
  `check_image_pins.py` read one `compose.yaml` as plain YAML and would stop
  seeing whatever moved out of it. Each file parses to the same document as
  before, so nothing needs a deploy for this. A copy nobody marks is still not
  compared, and neither are the settings that differ by stack.
