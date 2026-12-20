# Security and privacy

Being able to describe a network precisely is useful. Publishing a complete
fingerprint of a house is not. The repository is public, so what it publishes
is a decision, and so is what it withholds.

## Reporting a problem

If you find a misconfiguration, a leaked credential or a weakness in what is
published, report it privately:

- **[Open a draft security advisory](https://github.com/Gerrrt/HomeLab/security/advisories/new).**
  It stays private until it is fixed.
- Failing that, open an issue *without* details, asking for a contact.

Please never post a working credential, a capture, or anything that would let
someone reach the network before it can be fixed. A report is reproduced
against the repository, never by probing the house, and an exposed credential
is rotated before anything else, because a value that was public stays
public. [`SECURITY.md`](https://github.com/Gerrrt/HomeLab/blob/main/SECURITY.md)
has the whole process.

## How secrets are kept

- Secrets live only in files encrypted with **SOPS and age**, committed
  encrypted. `git log` shows which credential rotated and when, never to
  what.
- They are decrypted at deploy time into paths git ignores.
- **gitleaks** scans every pull request and the whole history.
- Each credential has a recorded owner and a maximum age, and a check reports
  any that has outlived it.

## What the repository never publishes

- **Full MAC addresses.** Only the vendor prefix, which says what a device is
  without identifying it.
- **Owner-linked device names.** Personal devices are listed by role, not by
  person.
- **Which camera covers which door.** That there are cameras is fine; the
  mapping is a physical-security detail.
- **The WAN address, firewall rule bodies and Wi-Fi configuration.**
- **The remote-access endpoint**, its port, and the dynamic DNS name and
  provider that would lead to it.
- **Anything in an image besides its pixels.** A check fails any tracked
  image carrying metadata a renderer does not need, such as a photo's GPS fix
  or a diagram's embedded source.

## What this site adds

This site goes further than the repository. It names no host, no internal
address and no segment, because a site reaches readers who never meant to
read a network inventory. [About this site](../reference/about-this-site.md)
explains the check that enforces it.

## The supply chain

- Every image is pinned by tag **and** digest, and the one image built here
  builds from a base pinned the same way.
- Every `docker run` in the repository resolves its image from
  `compose.yaml`, so an image that is not pinned there cannot be run at all.
- GitHub Actions are locked to verified commits by a lockfile that CI checks
  on every pull request.
- Each host refuses to deploy a commit that does not carry GitHub's
  signature.
