# Critique the office wall page

Read-only, except for `docs/wall/ideas.md`. Read `CLAUDE.md` first; its rules
apply here.

This repository is public. The ledger names no person, school, room,
calendar entry or household date, and a screenshot of the wall is never
committed: it shows the household's calendar. Describe what it shows instead.

## Inputs

- A screenshot of the wall at 1920x1080, passed as an argument, if there is
  one. Without it, read the page's source and say that the critique is from
  the source alone.
- `stacks/sensitive/wall/index.html`, `wall.css` and `wall.js`, and the
  wall section of `stacks/sensitive/README.md`.
- `docs/wall/ideas.md`, the ledger.

## Rubric

Score each from 0 to 2 and show the table:

1. **Five-second test.** Is "is everything OK?" answerable from about three
   metres?
2. **Exceptions only.** Is the normal state quiet?
3. **Age.** Does every value show, or imply, how old it is?
4. **Hierarchy.** One hero, at most six secondary things.
5. **Size.** Body text 28px or more, nothing under 20px
   (`scripts/check_wall_css.py` holds the floor).
6. **Contrast and colour.** Text at 4.5:1 or more on its surface, and no
   state told by red against green alone.
7. **Burn-in.** No static bright areas.
8. **Day and night.** Does it suit the room at both?
9. **Motion.** Only purposeful and slow.
10. **Household value.** Would someone who does not run the lab look at it?

## Output

At most five suggestions, ranked by value over effort. For each:

- the problem, tied to a rubric item;
- the change, with a mock-up: an HTML or CSS snippet, or an ASCII wireframe;
- the data source, which must already exist in the repository, or the fixed
  Caddy question it would need;
- the effort, S, M or L.

Never repeat an idea the ledger marks `rejected` unless you name what
changed. Append new ideas to the ledger's table as `proposed`, numbered after
the last. Leave `accepted`, `built` and `rejected` to the operator.
