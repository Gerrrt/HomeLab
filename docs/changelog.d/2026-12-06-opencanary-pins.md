- **The decoy image installs again: every pin follows OpenCanary's own.**
  After #2140 held Twisted, the build still failed with ResolutionImpossible,
  because Dependabot had also moved pyasn1, passlib, redis, setuptools and
  urllib3 past the exact versions opencanary 0.9.10 requires (#2117, #2118,
  #2120). `stacks/observability/opencanary/requirements.in` now names the one
  release and `requirements.txt` is compiled from it with hashes; the image
  builds and `pip check` finds nothing broken. `.github/dependabot.yml` ignores
  every dependency OpenCanary pins exactly, so a bump to one of them alone is
  never offered again. Corrects the entry for #2140, which held Twisted only.
