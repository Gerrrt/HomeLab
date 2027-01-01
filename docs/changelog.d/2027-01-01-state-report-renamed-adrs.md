- **The State of Elysian report lists a renumbered ADR by its current name.** A
  rehearsal of the first report found five dead links, which would have failed
  its pull request. Five ADRs were renumbered in Q4 2026 and the report listed
  each under its old file name. `scripts/state_of_elysian.py` now counts a rename
  as adding the new name, and leaves out a file that no longer exists.
