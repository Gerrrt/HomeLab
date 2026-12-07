- **Twisted is back at 26.4.0 for the OpenCanary decoy, and Dependabot leaves
  it alone.** #2120 moved it to a release candidate that OpenCanary's exact
  pin cannot install, so the image build failed with `ResolutionImpossible`
  and converge froze `prometheus` at 10:00 on 2026-12-06. Twisted now moves
  only when an OpenCanary release moves it. Needs `make converge-unfreeze
  STACK=observability` on `prometheus` once merged.
