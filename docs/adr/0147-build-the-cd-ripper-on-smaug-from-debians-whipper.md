# ADR-0147: Build the CD ripper on smaug from Debian's whipper

**Status:** Accepted · 2026-11 · supersedes the *nothing is built* premise of
[ADR-0069](0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)

> [!NOTE]
> **The packages are pinned and scanned, 2026-12-05.**
> [ADR-0184](0184-install-built-images-packages-from-the-snapshot-their-base-names.md)
> amends *The packages on top of the base are not scanned, and not bumped*:
> the Dockerfile installs from the Debian snapshot its pinned base names, so
> builds of one commit match, and the weekly CVE scan builds the image and
> scans it. The text here is left as written, per ADR-0001.

> [!NOTE]
> **whipper chmods in two places, not one, 2026-11-29.** *One patch*, below,
> says whipper calls `chmod` only when it copies its `.toc`. Fetching cover
> art, which `cdrip` turned on the same day, moves `cover.jpg` from `/tmp`
> into the album folder with `shutil.move`. Across filesystems that calls
> `copystat`, which chmods too. `cdrip_copymode.py` now ignores `EPERM` from
> both, and nothing else. The decision is unchanged. The text here is left
> as written, per ADR-0001.

## Context

[ADR-0114](0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md) put
MakeMKV on `smaug` for films. Its DVD-RW is also the only optical drive
beside the library. The household's Windows desktop has none, and the two
other drives in the house are in machines that are not part of the estate. The
household also wants its audio CDs in Navidrome. MakeMKV does not rip audio
CDs.

A good audio rip has a known shape: read each sector until two reads agree,
correct for the drive's read offset, and check the result against
AccurateRip, the database of other people's rips of the same pressing.
whipper does all three from a command line, tags from MusicBrainz, and
writes FLAC.

**No maintained image of it exists.** The upstream project published one and
stopped. The images on Docker Hub are personal builds of old versions, with
no stated source. Debian packages whipper and its readers (cdparanoia,
cdrdao) in its own archive, and ships security fixes for them.

ADR-0069 recorded that every image here is pulled and pinned by digest, and
nothing is built. It rejected a locally built image because it would sit
outside the three things that rest on that premise:

- `scripts/check_image_pins.py`, which requires a digest on every image.
- `scripts/scan-images.sh`, the weekly CVE scan of every pinned digest.
- Dependabot, which bumps the digests.

It also named a fourth, the healthcheck probe, and said each of these would
have to learn about `build:` first.

On 2026-11-28 a trial on `smaug`, in a compose project of its own, built
whipper from Debian's package and ripped a 13-track CD. Every track matched
AccurateRip, at confidence 193 to 196. It ran as uid 65534 with the
`cdrom` group and **no capabilities**, and it peaked at 106.5 MiB.

## Decision

**Build the ripper on `smaug`, from Debian's whipper package, on a base
image pinned by digest.** It is `cdrip` in `stacks/media/compose.yaml`, with
its build context in `stacks/media/cdrip/`. It runs behind its own profile,
`cd`, as a one-shot started by hand once per disc
([`rip-a-disc.md`](../runbooks/rip-a-disc.md)). It writes only into
`erebor/media/rips/`, like MakeMKV, and a person moves each album into
`music/`.

**The three checks learn about `build:`, in the same change.**

- `check_image_pins.py` fails a service with both `build:` and `image:`, a
  build context with no Dockerfile, and any `FROM` under `stacks/` without a
  `sha256:` digest or with a single-architecture tag.
- `scan-images.sh` scans every `FROM` under a stack directory, beside the
  compose images.
- Dependabot watches `stacks/media/cdrip/` and bumps the `FROM` digest.

The healthcheck probe is not needed. `cdrip` has no healthcheck, because a
one-shot that exits has no health to report.

**This replaces ADR-0069's premise, not its decision.** The JA4 scripts stay
vendored. ADR-0069 rejected a build for a speed-up the lab did not need. A
pulled image of whipper does not exist, so here the choice is between
building one and running no audio ripper at all.

**One patch, in the image.** `erebor/media` has `aclmode=restricted`, so ZFS
refuses `chmod` on its files. whipper calls `chmod` in exactly one place,
when it copies its `.toc` file, and the trial's first rip died there.
`cdrip_copymode.py` makes that call ignore `EPERM` and nothing else. The
folder's inherited ACL already sets what the `chmod` would have.

## Consequences

- **The packages on top of the base are not scanned, and not bumped.** The
  CVE scan reads the base image's digest. whipper, cdparanoia, cdrdao and
  flac come from Debian at build time, at whatever version the archive holds
  that day. Two things bound this. Debian ships security fixes for them. The
  container has no capabilities, no port and no network listener, reads only
  the disc, and writes only into `rips/`. **Rebuild with `--pull --no-cache`
  after a Dependabot bump of the base**, so the packages come with it.
- **The build is not reproducible.** Two builds a month apart can install
  different package versions over the same base digest. That is accepted for
  a tool that runs a few times a year, and it is why the rebuild is the
  first step after a bump.
- **`docker image prune -a` on `smaug` deletes the image**, because no
  running container uses it. The next run fails until `docker compose build
  cdrip` runs again, which takes about 90 seconds.
- **The drive's offset and cache result live in `apps/cdrip/config`.** They
  are measured once, by `build-the-nas.md` §6.14, and are not backed up. The
  two commands that wrote them rebuild them in minutes.
- **It never runs beside MakeMKV.** Both open the same drive. The runbook's
  guard refuses while `media-makemkv` exists.
- **The drive reads DVDs and CDs, not Blu-ray.** A soundtrack on a Blu-ray
  cannot be ripped here, by this or by MakeMKV.
- **This is the estate's first locally built image.** A second one
  follows this pattern: a `FROM` pinned by digest, a Dependabot entry for
  its directory, and no `image:` beside the `build:`.
