#!/usr/bin/env python3
"""Check that compose health dependencies can actually be satisfied.

`depends_on: <svc>: condition: service_healthy` waits for <svc> to report
healthy. If <svc> declares no healthcheck it never will, and everything
downstream hangs forever with no error — the stack simply never finishes
starting.

That happened here: Loki's image is gcr.io/distroless/static:nonroot, which
contains only /usr/bin/loki — no shell, no wget, no curl. The healthcheck
execed wget, which cannot exist, so Loki was permanently "starting" and both
Grafana and Alloy blocked on it. Nothing logged an error; `make up` just sat
there.

Two layers, because they need different things:

  * The static layer needs python3 and nothing else. It flags a service_healthy
    dependency on a service with no healthcheck, a malformed `test:`, and a
    healthcheck on an image whose *reference* names a distroless base.
  * --probe needs a docker daemon. It execs each healthcheck's binary inside
    that service's pinned image and fails if the runtime cannot find it. That
    is the actual invariant. It replaces a hand-maintained list of known
    no-userland images, which could only ever be right about the images
    somebody had thought to check (#79).

One more thing rides on these healthchecks, so it is checked here too.
scripts/reload-config.sh classifies a failed reload by asking the service
whether it is listening — `wget --spider -q http://localhost:<port>/-/healthy`,
which is the same probe each of those services already declares here. That made
the endpoint and the ports in that script's SERVICES array a copy of what is in
this file, with nothing holding the two together, so the last section of main()
reads the array back out and requires each entry to match the healthcheck it is
standing on (#80).

That cross-check changed shape when a second stack arrived (#263, #264).
SERVICES is the union across every stack, and reload-config.sh now skips
entries the stack it is reloading does not declare — so "not defined in this
compose file" stopped being a defect on its own. It is split in two instead,
and the pair is strictly stronger than the single check it replaces:

  * per file, an entry that stack DOES declare must carry the healthcheck the
    probe stands on — unchanged, and now applied to every stack rather than
    only to the estate's;
  * across the complete set of stacks, every entry must be declared SOMEWHERE.
    That is what still catches an array naming a service nothing has, which is
    the case the old "not defined" message existed for.

Six checks here are about hardening rather than health, because this is the
script that already parses every service: no path to the Docker socket except
through the proxy (#836), no socket proxy that is not running the repository's
HAProxy config, no socket proxy that shares a network with any service but
Alloy, no long-running service without
`no-new-privileges` unless NNP_EXEMPT records why (#845), no official
postgres that starts as anyone but 999:999, which the CVE scan's gosu skip
stands on (#995), and no long-running service without `cap_drop: [ALL]`, a
read-only root and a non-root user unless HARDENING_EXEMPT records why. The
user of an image with no `user:` in compose is read under --probe only.

The completeness half is --cross-stack, the one mode that discovers the stacks
itself. Every other run checks one compose file: the path given, or
stacks/observability/compose.yaml when none is, and no claim about the whole
repository can follow from one stack.

Usage: scripts/check_compose_health.py [--probe] [--proof-cache <path>] [compose.yaml]
       scripts/check_compose_health.py --self-test
       scripts/check_compose_health.py --cross-stack
"""

from __future__ import annotations

import hashlib
import itertools
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()

REPO = pathlib.Path(__file__).resolve().parent.parent
DEFAULT = REPO / "stacks/observability/compose.yaml"

# Docker runs a CMD-SHELL test, and a string-form test, as `/bin/sh -c <string>`.
# So for both of those the binary that has to exist is the shell, not whatever
# the string happens to name first.
SHELL = "/bin/sh"

# The reference-level heuristic. It is not the authority any more — --probe is,
# and it execs the binary — but it costs nothing, needs no docker daemon, and is
# the only distroless check a `make validate` on a docker-less host gets.
#
# It was never sufficient alone: the image that caused this script to exist was
# `grafana/loki`, which matches none of these markers. That gap used to be
# papered over by a hand-maintained list of image names, which was right only
# about the images somebody had thought to check (#79). The probe closes it.
DISTROLESS_MARKERS = ("distroless", "/static", "scratch")

# The successor to that list, and the reason deleting it loses nothing. It
# asserted "grafana/loki has no userland" on trust; this asserts the same thing
# by exec'ing into the pinned image under --probe.
#
# Not an exemption list and not a heuristic: every entry is a claim compose.yaml
# makes in prose to justify a service having NO healthcheck ("No healthcheck on
# loki, deliberately"). Probing it is what stops the prose going stale. If one
# of these ever turns up present, the fix is to delete the entry and give the
# service the healthcheck it can now support.
ABSENT_BINARIES = {"loki": (SHELL, "wget"), "bloodhound": (SHELL, "wget")}

# Bounds a probe that blocks rather than exits. --network none already makes a
# network binary fail instantly; this covers everything else. Same env-override
# shape as BOOT_SECONDS in scripts/check_loki_rules.sh.
PROBE_TIMEOUT = int(os.environ.get("PROBE_TIMEOUT", "60"))

# `docker run` reserves 125/126/127 for its own failures, so they are
# distinguishable from the exit status of a binary that ran. The wording of the
# runtime's message drifts between runc versions; these are the shapes seen:
#   exec: "wget": executable file not found in $PATH
#   exec: "/bin/sh": stat /bin/sh: no such file or directory
NOT_FOUND = re.compile(
    r"executable file not found|no such file or directory|exec format error",
    re.IGNORECASE,
)
PROBE_COUNTER = itertools.count()
NUMERIC_USER = re.compile(r"\d+(:\d+)?")

# scripts/reload-config.sh reloads these services by name and port, and decides
# whether a failed reload was a refusal or a not-listening-yet by probing
# http://localhost:<port>/-/healthy. That URL is hardcoded there rather than
# carried alongside each entry, because it would be the same string four times
# and a list with four chances to disagree is worse than a constant with none —
# but it leaves the port, and the endpoint, duplicated across two files.
#
# So read the array back and check it, in the spirit of the rest of this script:
# a claim one file makes about another is asserted, not trusted. Scraping a bash
# array with a regex is what check_docs.py already does to keep prose honest
# (#73). It catches a port changing here and not there, a service being added to
# the reload list without a healthcheck to probe, and /-/healthy moving.
RELOAD_SCRIPT = REPO / "scripts/reload-config.sh"
RELOAD_SERVICES = re.compile(r"^SERVICES=\((.*?)^\)", re.MULTILINE | re.DOTALL)
RELOAD_ENTRY = re.compile(r"^\s*([A-Za-z0-9_.-]+):(\d+)\s*$")
RELOAD_PROBE_PATH = "/-/healthy"


def note(message: str) -> None:
    """Progress, to stderr. A probe pass is slow enough to look hung."""
    print(f"\033[0;34m--\033[0m {message}", file=sys.stderr)


# For --self-test only, so a failing fixture is findable in a CI log. The same
# three scripts/collect_silences.py uses.
RED = "\033[0;31m"
GREEN = "\033[0;32m"
OFF = "\033[0m"


def looks_distroless(image: str) -> bool:
    """True if the image *reference* advertises a base with no userland.

    A deliberately weak guess — see DISTROLESS_MARKERS. --probe is what knows.
    """
    return any(marker in image.lower() for marker in DISTROLESS_MARKERS)


def healthcheck_binary(test: object) -> tuple[str | None, str | None]:
    """(binary that must exist, reason it cannot be determined).

    (None, None) means there is nothing to check.
    """
    if isinstance(test, str):
        return SHELL, None
    if not isinstance(test, list) or not test:
        return None, "healthcheck test is neither a string nor a non-empty list"
    if test[0] == "NONE":
        return None, None
    if test[0] == "CMD-SHELL":
        return SHELL, None
    if test[0] == "CMD":
        if len(test) > 1:
            return str(test[1]), None
        return None, 'healthcheck test is ["CMD"] with no command after it'
    # The compose spec requires the first element to be NONE, CMD or CMD-SHELL.
    # A bare list is not a shorthand — it is a typo that `docker compose config`
    # accepts, and it walked straight past the previous version of this check.
    return None, (
        f"healthcheck test is a list starting {test[0]!r}; it must start with "
        f"CMD, CMD-SHELL or NONE, so docker cannot run it as written"
    )


def reload_entries() -> tuple[list[tuple[str, str]], list[str]]:
    """The SERVICES array from reload-config.sh, as (name, port) pairs.

    Split out of reload_probe_problems() so the completeness check across
    stacks and the per-stack healthcheck check read the identical parse. Two
    readers of one hand-rolled scraper is how they come to disagree about what
    the array says.
    """
    if not RELOAD_SCRIPT.exists():
        return [], [f"{RELOAD_SCRIPT.name} is missing; nothing reloads these services"]

    source = RELOAD_SCRIPT.read_text(encoding="utf-8")
    block = RELOAD_SERVICES.search(source)
    if not block:
        return [], [
            (
                f"could not find the SERVICES=( ... ) array in {RELOAD_SCRIPT.name} — "
                f"it was reshaped, and this check has been reading nothing ever since"
            )
        ]

    problems: list[str] = []
    entries: list[tuple[str, str]] = []
    for line in block.group(1).splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        entry = RELOAD_ENTRY.match(line)
        if not entry:
            problems.append(
                f"{RELOAD_SCRIPT.name} SERVICES contains {line.strip()!r}, which is "
                f"not the service:port this check knows how to verify"
            )
            continue
        entries.append((entry.group(1), entry.group(2)))

    if not entries and not problems:
        problems.append(f"{RELOAD_SCRIPT.name} SERVICES is empty")
    return entries, problems


def reload_probe_problems(services: dict, compose_name: str) -> list[str]:
    """Where reload-config.sh's SERVICES array disagrees with the healthchecks.

    Scoped to the entries THIS compose file declares. An entry it does not
    declare is not a defect here: SERVICES is the union across stacks, and
    reload-config.sh skips what a stack does not define, so `stacks/lab` having
    no alertmanager is the arrangement rather than a fault. That an entry
    exists in no stack at all is still caught — by the completeness check in
    main(), which is the only place that knows it is looking at every stack.
    """
    entries, problems = reload_entries()
    if not entries:
        return problems

    for name, port in entries:
        svc = services.get(name)
        if svc is None:
            continue

        expected = f"http://localhost:{port}{RELOAD_PROBE_PATH}"
        check = (svc or {}).get("healthcheck")
        if not isinstance(check, dict) or check.get("disable"):
            problems.append(
                f"{RELOAD_SCRIPT.name} probes {expected} to tell a refused reload "
                f"from a service that is not listening yet, but {name} declares no "
                f"healthcheck here — so nothing proves that URL answers, and a "
                f"refused reload would be reported as a timeout instead"
            )
            continue

        test = check.get("test")
        urls = [
            str(part)
            for part in (test if isinstance(test, list) else [test])
            if isinstance(part, str) and part.startswith(("http://", "https://"))
        ]
        if expected not in urls:
            problems.append(
                f"{RELOAD_SCRIPT.name} probes {expected} for {name}, but its "
                f"healthcheck in {compose_name} uses {urls or ['no URL at all']} — "
                f"the port or the endpoint has drifted between the two files, and "
                f"the reload would misreport a bad config as a timeout"
            )

    return problems


def docker_unavailable() -> str | None:
    """An error message if --probe cannot run, None if it can."""
    try:
        proc = subprocess.run(["docker", "info"], capture_output=True, check=False)
    except (FileNotFoundError, OSError):
        proc = None
    if proc is not None and proc.returncode == 0:
        return None
    return (
        "--probe needs a working docker daemon, and `docker info` failed. "
        "Drop --probe to run the static checks alone — they need python3 only, "
        "but they cannot tell you what is inside an image."
    )


# What a registry says when it throttles a pull. ghcr.io words it two ways:
# `toomanyrequests: retry-after: …, allowed: N/minute`, and the same tail
# without the word (2026-12-22). The second needs both halves of the tail, so
# no other registry error matches. check_gosu_skip.sh's throttled() is the same
# test in bash; change both together.
THROTTLE_RE = re.compile(r"toomanyrequests|retry-after: [^,\n]+, allowed: \d+/minute", re.IGNORECASE)

# Pauses, in seconds, between pull attempts when the registry throttles, as
# THROTTLE_RE reads it. Three retries, 85 s in all, is bounded enough for CI and
# long enough to outlast a per-minute throttle.
PULL_RETRY_PAUSES = (5, 20, 60)

# --- the proof cache -------------------------------------------------------
#
# What a probe establishes is "binary B can be exec'd inside image reference R".
# When R is pinned by digest that claim is about an immutable artefact: the
# bytes cannot change under the reference, so the answer cannot change either.
# Re-establishing it on every pull request is what made this step pull ~8 GB
# from ghcr.io for diffs that were Markdown only, and ghcr.io throttled those
# pulls — anonymously on 2026-09-21, and again on 2026-09-22 with a working
# `docker login`, where the retry spent its whole 5/20/60 budget and the fourth
# attempt still failed (#602).
#
# So the proof is cached instead of the image. A few KB of digests rather than
# gigabytes of layers, and nothing about the check weakens:
#
#   * --probe stays unconditional and still fails rather than skips with no
#     daemon. This is not a path filter and not a skip — every target is still
#     accounted for, and one whose proof is not held is pulled and exec'd.
#   * ONLY digest-pinned references are cacheable. A tag can be moved under you;
#     a digest cannot. is_digest_pinned() below is the whole safety argument,
#     and check_image_pins.py already requires every image to carry one.
#   * A proof is void when the prober changes. The cache carries a hash of this
#     file, and a mismatch discards every entry rather than trusting proofs made
#     by logic that no longer exists.
#
# The cache is an optimisation of an immutable fact, not a record of what was
# checked: losing it costs a slow run, never a missed defect.
PROOF_CACHE_HEADER = "# homelab probe proofs v1"
PROOF_CACHE_LOGIC = "# prober-sha256: "


def is_digest_pinned(image: str) -> bool:
    """True if this reference names immutable bytes rather than a moving tag."""
    return "@sha256:" in image


def prober_sha256() -> str:
    """A hash of this file, so a proof cannot outlive the logic that made it."""
    return hashlib.sha256(pathlib.Path(__file__).resolve().read_bytes()).hexdigest()


def load_proofs(path: pathlib.Path | None) -> set[tuple[str, str, str]]:
    """Proofs held for the CURRENT prober. Anything else is discarded.

    Every failure to read is an empty set rather than an error: a cache that
    cannot be read means the work is done again, which is the safe direction and
    the state every run was in before this existed.
    """
    if path is None or not path.exists():
        return set()
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return set()
    if not lines or lines[0].strip() != PROOF_CACHE_HEADER:
        return set()
    logic = next((line for line in lines if line.startswith(PROOF_CACHE_LOGIC)), "")
    if logic[len(PROOF_CACHE_LOGIC) :].strip() != prober_sha256():
        note("proof cache was written by a different prober — proving again")
        return set()
    proofs = set()
    for line in lines:
        if line.startswith("#") or not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) == 3 and is_digest_pinned(parts[0]):
            proofs.add((parts[0], parts[1], parts[2]))
    return proofs


def save_proofs(path: pathlib.Path | None, proofs: set[tuple[str, str, str]]) -> None:
    """Write the proofs held after this run. Never fatal — see load_proofs."""
    if path is None:
        return
    body = "\n".join("\t".join(entry) for entry in sorted(proofs) if is_digest_pinned(entry[0]))
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(
            f"{PROOF_CACHE_HEADER}\n{PROOF_CACHE_LOGIC}{prober_sha256()}\n{body}\n",
            encoding="utf-8",
        )
    except OSError as exc:
        note(f"could not write the proof cache ({exc}) — the next run reproves")


def ensure_image(
    image: str,
    *,
    run: Callable[..., subprocess.CompletedProcess] = subprocess.run,
    sleep: Callable[[float], None] = time.sleep,
) -> str | None:
    """Pull the image if it is not local. An error line, or None on success.

    Pulled in its own pass so a registry failure is reported as a registry
    failure. The probe itself then runs with --pull never, which makes every
    non-zero exit attributable to the binary rather than to the network.

    A registry that throttles the pull (THROTTLE_RE) is retried after a pause
    before it is reported. ghcr.io throttles a GitHub runner's shared egress by the
    minute — one image in the sensitive stack failed that way on a docs-only
    PR, twice, eight minutes apart, while the same manifest fetched clean from
    anywhere else — so one attempt is not a verdict on the healthcheck the
    pull exists to probe. Anything else the registry says is reported on the
    first attempt: a bad digest or a missing tag does not get better by
    waiting.

    `run` and `sleep` are injected so --self-test can drive this loop without a
    daemon and without spending the pauses. A registry cannot be asked to
    rate-limit on demand, so fixtures are the only way either branch above is
    ever taken outside CI. They are keyword-only and default to the real
    things, so the one production caller is unchanged.
    """
    if not run(["docker", "image", "inspect", image], capture_output=True, check=False).returncode:
        return None
    note(f"pulling {image}")
    for pause in (*PULL_RETRY_PAUSES, None):
        proc = run(
            ["docker", "pull", "--quiet", image],
            capture_output=True,
            text=True,
            check=False,
        )
        if not proc.returncode:
            return None
        output = (proc.stderr or proc.stdout or "").strip()
        detail = output.splitlines()
        last = detail[-1] if detail else f"docker pull exited {proc.returncode}"
        if pause is None or not THROTTLE_RE.search(output):
            return last
        note(f"{image}: throttled by the registry, retrying in {pause}s")
        sleep(pause)
    return last  # not reached: the final attempt returns above


def probe_binary(image: str, binary: str, user: str | None) -> tuple[str, str]:
    """Exec `binary` inside `image`. Returns (verdict, detail).

    Verdicts: present, absent, unusable, undecidable, error.

    --entrypoint with no arguments after the image clears the image's CMD, so
    the bare binary runs. What it then does is irrelevant — busybox wget with no
    arguments prints usage and exits 1, and that is a pass. The only question is
    whether the runtime could exec it at all, which is exactly the question a
    Docker healthcheck asks.

    On the image operand: check_image_pins.py scans the Makefile, *.sh, the
    workflows and the runbooks, not *.py, so these `docker run`s are outside it.
    That is correct rather than a gap — the reference here comes straight off
    the service being validated in compose.yaml, which is a stronger guarantee
    than tracing a literal back through scripts/image-for.sh. The rule it
    enforces still binds: nothing in this file may ever name an image itself,
    not even a fallback like busybox.
    """
    name = f"compose-health-probe-{os.getpid()}-{next(PROBE_COUNTER)}"
    command = [
        "docker",
        "run",
        "--rm",
        # No network, so a probe binary that would dial something fails at once
        # instead of blocking on a connect — and so this can never touch the
        # network under test.
        "--network",
        "none",
        "--pull",
        "never",
        "--name",
        name,
    ]
    # Run as the uid the healthcheck would, when compose names one literally, so
    # "present but not executable by that user" is caught too. The ${RENDER_UID}
    # services are read unresolved by safe_load and get the image default.
    if user:
        command += ["--user", user]
    command += ["--entrypoint", binary, image]
    try:
        proc = subprocess.run(
            command,
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            timeout=PROBE_TIMEOUT,
            check=False,
        )
    except subprocess.TimeoutExpired:
        subprocess.run(["docker", "rm", "-f", name], capture_output=True, check=False)
        # It got far enough to block, so it exists.
        return "present", f"still running after {PROBE_TIMEOUT}s"

    stderr = (proc.stderr or "").strip()
    # The first line, not the last: docker follows its own diagnostic with a
    # blank line and "Run 'docker run --help' for more information", which is
    # the least useful thing it said.
    lines = [line for line in stderr.splitlines() if line.strip()]
    first = lines[0] if lines else ""
    if proc.returncode == 125:
        # docker itself failed — a bad flag, or the image missing under
        # --pull never. Not a statement about the binary.
        return "error", first or "docker run exited 125"
    if proc.returncode == 126:
        return "unusable", first or "docker run exited 126"
    if proc.returncode == 127:
        if NOT_FOUND.search(stderr):
            return "absent", first
        # 127 can also be the binary's own exit status. Refusing to guess is
        # the point: an unverified probe must not read as a verified one.
        return "undecidable", first or "exited 127 with no message"
    return "present", ""


def bind_source_problems(compose_path: pathlib.Path, services: dict) -> list[str]:
    """A file-shaped bind source that is really a directory.

    Docker creates a bind mount's source when it does not exist, and it always
    creates a *directory*, owned by root. So a mistyped path in `volumes:`
    produces no error at all: `make up` silently makes the directory, mounts an
    empty one where a config file should be, and the service starts and reads
    nothing. That is how `loki/config.yaml` came to be an empty root-owned
    directory that survived from 2026-08-29 until #213 — nothing referenced it,
    and being empty, git could not track it either.

    It is the same silent-empty shape `docs/observability.md` warns about for
    the ruler's `<directory>/<tenant>/` path, and it deserves the same
    treatment: something has to look, because nothing fails.

    The test is "names a file, exists as a directory", which is precise enough
    to need no allowlist. Absence is deliberately NOT a problem — `.rendered/`
    and the certificates are generated before `make up` and are legitimately
    missing in a fresh clone, so requiring existence would fail a clean checkout
    for no reason. Only a directory sitting where a file belongs is reported,
    and removing one needs root, so this reports rather than repairs.
    """
    problems = []
    for name, svc in services.items():
        for volume in (svc or {}).get("volumes") or []:
            if not isinstance(volume, str):
                continue
            source = volume.split(":")[0]
            if not source.startswith("."):
                continue
            if not pathlib.PurePath(source).suffix:
                continue
            resolved = (compose_path.parent / source).resolve()
            if resolved.is_dir():
                problems.append(
                    f"{name} mounts {source}, which names a file but is a "
                    f"directory on disk — docker creates a directory when a "
                    f"bind source is missing, so this is a mount of nothing "
                    f"(remove it: rmdir {resolved})"
                )
    return problems


# Every host path through which a container reaches the Docker socket (#836).
# On Ubuntu /var/run is a symlink to /run, so the two spellings are one file.
DOCKER_SOCKETS = {"/var/run/docker.sock", "/run/docker.sock"}
SOCKET_DIRS = {"/run", "/var/run"}
# The one image allowed to hold the socket: the allowlisting proxy (#193).
SOCKET_PROXY_IMAGE = "tecnativa/docker-socket-proxy:"


def _mounts(svc: dict) -> tuple[list[tuple[str, str]], set[str]]:
    """(source, target) for each bind, and the set of tmpfs targets."""
    binds, tmpfs = [], set()
    for volume in svc.get("volumes") or []:
        if isinstance(volume, str):
            parts = volume.split(":")
            binds.append((parts[0], parts[1] if len(parts) > 1 else parts[0]))
        elif isinstance(volume, dict):
            if volume.get("type") == "tmpfs":
                tmpfs.add(str(volume.get("target", "")).rstrip("/"))
            else:
                binds.append((str(volume.get("source", "")), str(volume.get("target", ""))))
    entries = svc.get("tmpfs") or []
    for entry in [entries] if isinstance(entries, str) else entries:
        tmpfs.add(str(entry).split(":")[0].rstrip("/"))
    return binds, tmpfs


def socket_mount_problems(services: dict) -> list[str]:
    """Any path to the Docker socket for anything but the socket proxy (#836).

    `:ro` on the socket is close to decorative: read-only applies to the
    socket file, not the API behind it, and that API will create a container
    with / mounted read-write. So a bare mount is root on the host, and a
    compromised collector with one is root on a host that holds an age key.
    #193 put the estate's Alloy behind docker-socket-proxy, and three other
    stacks kept the bare mount for months, because nothing looked. This looks.

    Three shapes, because review of #836 found the first was not the only one:

      the socket itself, as /var/run/docker.sock or /run/docker.sock;
      its directory, /run or /var/run, which carries it along;
      the host's / anywhere, which carries /run, unless <target>/run is
      masked by a tmpfs. A read-only mount does not stop connect() on a
      socket, and Alloy runs as the socket's owner, so `/:/rootfs:ro` handed
      every collector the API the proxy was meant to stand in front of.

    The test is the image, not the service name, so renaming the proxy is not
    a way past it.
    """
    problems = []
    for name, svc in services.items():
        svc = svc or {}
        if str(svc.get("image", "")).startswith(SOCKET_PROXY_IMAGE):
            continue
        binds, tmpfs = _mounts(svc)
        for source, target in binds:
            src = source.rstrip("/") or "/"
            if src in DOCKER_SOCKETS or src in SOCKET_DIRS:
                problems.append(
                    f"{name} mounts {source}, which is or holds the Docker "
                    f"socket. `:ro` does not stop POST /containers/create, so "
                    f"this is root on the host. Give it docker-socket-proxy "
                    f"(GET-only, as stacks/observability does) and "
                    f"DOCKER_API=tcp://docker-socket-proxy:2375 (#193, #836)"
                )
            elif src == "/" and f"{target.rstrip('/')}/run" not in tmpfs:
                problems.append(
                    f"{name} mounts the host's / at {target} without masking "
                    f"{target.rstrip('/')}/run, so the Docker socket is reachable at "
                    f"{target.rstrip('/')}/run/docker.sock, around any proxy: a "
                    f"read-only mount does not stop connect(). Add "
                    f"`tmpfs: [{target.rstrip('/')}/run:size=64k,mode=0755]` (#836)"
                )
    return problems


# Where every socket proxy reads its HAProxy config from, and how it is told to
# (Tecnativa/docker-socket-proxy#182). The image's own template allows the
# whole /containers prefix whenever CONTAINERS=1, which includes the GET
# endpoints that copy files out of a container. The repository's copy allows
# three paths instead. That copy only applies if haproxy is pointed at it, so a
# proxy that drops either line below runs the image's template again, still
# looks healthy, and still serves every request Alloy makes.
SOCKET_PROXY_CONFIG_DIR = REPO / "stacks/observability/docker-socket-proxy"
SOCKET_PROXY_CONFIG_TARGET = "/usr/local/etc/socket-proxy"
SOCKET_PROXY_COMMAND = ["haproxy", "-f", f"{SOCKET_PROXY_CONFIG_TARGET}/haproxy.cfg"]


def socket_proxy_config_problems(compose_path: pathlib.Path, services: dict) -> list[str]:
    """A socket proxy that is not running the repository's HAProxy config.

    Both halves are needed. The mount alone changes nothing, because the image
    starts haproxy on the /tmp copy of its own template. The command alone
    fails at start, which at least is loud. The mount is a directory, not the
    file, so a `git checkout` that replaces the file is seen at once instead of
    leaving the container on the old inode (check_mounted_config.py's #355).
    Read-only, because nothing in the proxy should be able to rewrite its own
    rules.

    Keyed on the image, like socket_mount_problems, so a renamed proxy is still
    checked.
    """
    problems = []
    for name, svc in services.items():
        svc = svc or {}
        if not str(svc.get("image", "")).startswith(SOCKET_PROXY_IMAGE):
            continue
        at_target = False
        for volume in svc.get("volumes") or []:
            if not isinstance(volume, str):
                continue
            parts = volume.split(":")
            if len(parts) < 2 or parts[1].rstrip("/") != SOCKET_PROXY_CONFIG_TARGET:
                continue
            at_target = True
            source = (compose_path.resolve().parent / parts[0]).resolve()
            if source != SOCKET_PROXY_CONFIG_DIR.resolve():
                problems.append(
                    f"{name} mounts {parts[0]} at {SOCKET_PROXY_CONFIG_TARGET}, but the "
                    f"socket proxies' config is {SOCKET_PROXY_CONFIG_DIR.relative_to(REPO)}"
                )
            elif "ro" not in (parts[2].split(",") if len(parts) > 2 else []):
                problems.append(f"{name} mounts its HAProxy config read-write; add :ro")
        if not at_target:
            problems.append(
                f"{name} does not mount {SOCKET_PROXY_CONFIG_DIR.relative_to(REPO)} at "
                f"{SOCKET_PROXY_CONFIG_TARGET}, so it runs the image's own template, "
                f"where CONTAINERS=1 also allows /containers/{{id}}/archive and /export "
                f"(Tecnativa/docker-socket-proxy#182)"
            )
        if svc.get("command") != SOCKET_PROXY_COMMAND:
            problems.append(
                f"{name} has command {svc.get('command')!r}, not {SOCKET_PROXY_COMMAND!r}. "
                f"Without it haproxy reads the image's template, whatever is mounted"
            )
    return problems


# The proxy's one client. Both the name and the image, so neither a second
# Alloy (stacks/lab's ingest-relay is one, and it is published) nor another
# image renamed `alloy` counts as the collector the proxy is there for.
SOCKET_PROXY_CLIENT = "alloy"
SOCKET_PROXY_CLIENT_IMAGE = "grafana/alloy:"


def _network_namespaces(name: str, svc: dict) -> set[str]:
    """The namespaces a service can reach peers in, as comparable keys.

    A `networks:` list or mapping is its networks; neither, and no
    `network_mode`, is compose's `default`. `network_mode: service:<x>` (or
    `container:<x>`) is x's own namespace, which is a network shared with x
    in all but name, so every service also carries a key for its own.
    `host` is kept as a key, `none` reaches nothing.
    """
    keys = {f"service:{name}"}
    mode = str(svc.get("network_mode") or "")
    if mode:
        kind, _, target = mode.partition(":")
        if kind in {"service", "container"}:
            keys.add(f"service:{target}")
        elif kind == "host":
            keys.add("host")
        return keys
    networks = svc.get("networks")
    if networks is None:
        keys.add("network:default")
    else:
        keys.update(f"network:{n}" for n in networks)
    return keys


def socket_proxy_network_problems(services: dict) -> list[str]:
    """A socket proxy reachable from any service but Alloy.

    The proxy is GET-only, but GET /containers/{id}/json is on its allowlist
    (docker.alloy's discovery needs it) and returns the container's whole
    `Config.Env`. So every service that can open a connection to it can read
    every secret this host passes as an environment variable: in soc, the
    indexer's password and the ingest token. Until 2026-12-21 the soc and
    bloodhound proxies shared their stack's one network with every service;
    stacks/lab and stacks/observability already put the proxy alone with Alloy
    on an internal network.

    The rule is sharing, not the network's name or `internal:`, because sharing
    is the exposure. Keyed on the image, like the two checks above, so a
    renamed proxy is still checked.
    """
    problems = []
    for proxy, psvc in services.items():
        psvc = psvc or {}
        if not str(psvc.get("image", "")).startswith(SOCKET_PROXY_IMAGE):
            continue
        reach = _network_namespaces(proxy, psvc)
        if "host" in reach:
            problems.append(
                f"{proxy} runs with network_mode: host, so its API listens on the "
                f"host's interfaces, where every container and the network reach it. "
                f"Give it an `internal: true` network shared with Alloy alone"
            )
            reach.discard("host")
        for name, svc in services.items():
            svc = svc or {}
            if name == proxy:
                continue
            if name == SOCKET_PROXY_CLIENT and str(svc.get("image", "")).startswith(SOCKET_PROXY_CLIENT_IMAGE):
                continue
            for shared in sorted(reach & _network_namespaces(name, svc)):
                problems.append(
                    f"{name} shares {shared} with {proxy}, the Docker socket proxy, "
                    f"which serves /containers/{{id}}/json and so every container's "
                    f"environment. Put the proxy alone with Alloy on an "
                    f"`internal: true` network, as stacks/lab/compose.yaml does"
                )
    return problems


# Every long-running service carries `no-new-privileges` (#845). The estate
# put it on every service in #186, the sensitive tier on every one of its own,
# and then three stacks on VLAN 30 — the segment that exists to hold attackers —
# shipped nine services without it, because nothing looked. It is free: it
# stops execve from ever raising privilege, so a setuid binary a later image
# bump brings cannot be used, and a service that does not need it to start
# loses nothing.
#
# "Long-running" is a restart policy, not the absence of a profile: `renderer`
# is profiled and still runs for as long as the `capture` profile is up, while
# the one-shot lint and scan tools have no restart policy at all.
#
# An exemption is a reason, written here, keyed by (stack directory, service)
# because `wazuh.manager` in soc and in scratch are two services. Like
# ABSENT_BINARIES, it is checked in both directions by --cross-stack: an entry
# for a service that is gone, or that has since gained the option, is stale.
#
# Empty since #954, and meant to stay that way: its one entry, `renderer`, was
# measured and now carries the option like everything else. An entry here is a
# finding with a reason, never a way to make CI green.
NNP_EXEMPT: dict[tuple[str, str], str] = {}
LONG_RUNNING_RESTARTS = {"always", "unless-stopped", "on-failure"}


def has_no_new_privileges(svc: dict) -> bool:
    """True if security_opt sets no-new-privileges, in either spelling."""
    for opt in svc.get("security_opt") or []:
        opt = str(opt).replace("=", ":")
        if opt == "no-new-privileges" or opt == "no-new-privileges:true":
            return True
    return False


def privilege_problems(services: dict, stack: str, exempt: dict[tuple[str, str], str] | None = None) -> list[str]:
    """A long-running service without no-new-privileges and no recorded reason.

    `exempt` is NNP_EXEMPT unless --self-test hands it a fixture, so the
    fixtures do not depend on what the real allowlist happens to hold.
    """
    exempt = NNP_EXEMPT if exempt is None else exempt
    problems = []
    for name, svc in services.items():
        svc = svc or {}
        restart = str(svc.get("restart", "no")).split(":")[0]
        if restart not in LONG_RUNNING_RESTARTS:
            continue
        if has_no_new_privileges(svc) or str(exempt.get((stack, name), "")).strip():
            continue
        problems.append(
            f"{name} is long-running (restart: {restart}) but does not set "
            f"`security_opt: [no-new-privileges:true]`. It costs nothing and "
            f"stops a setuid binary from ever raising privilege; add it, or "
            f"record why not in NNP_EXEMPT in {pathlib.Path(__file__).name} (#845)"
        )
    return problems


# The rest of the hardening every long-running service carries, held the way
# no-new-privileges is above. On 2026-11-29 every one of the 69 long-running
# services dropped every capability, and the Docker socket reached only the six
# socket proxies, which socket_mount_problems() already holds. What varied was
# a read-only root and a non-root user:
#
#   * `cap_drop: [ALL]` has no exemption. A service that needs a capability
#     adds it back with cap_add, which keeps the list of what it holds in the
#     file, where review sees it.
#   * `read_only: true`, unless HARDENING_EXEMPT records why not.
#   * not root, unless HARDENING_EXEMPT records why. A `user:` in compose
#     decides it statically. With no `user:`, the image's own USER decides,
#     and only --probe can read that (`docker image inspect`). Without
#     --probe such a service is not judged: the static layer cannot know, and
#     guessing from the image name is the DISTROLESS_MARKERS mistake.
#
# An exemption is keyed like NNP_EXEMPT, by (stack directory, service), and
# holds one reason per rule it excuses. Every reason here was read off the
# comment the stack already carries above that service, which is where the
# measurement is. --cross-stack checks the table both ways, as it does
# NNP_EXEMPT: an entry for a service that is gone, a rule it no longer
# breaks, or a blank reason is stale.
HARDENING_RULES = ("read_only", "root")
_INDEXER_RO = (
    "`docker diff`: the entrypoint creates config/opensearch.keystore beside the files "
    "the image ships in config/, and writes /var/log/wazuh-indexer; see stacks/soc"
)
_MANAGER_RO = (
    "s6-overlay writes /run, the cont-init scripts rewrite /etc, and the daemons write "
    "/var/ossec: 320 paths in `docker diff`; see stacks/soc"
)
_VELOCIRAPTOR_RO = (
    "the entrypoint writes the generated config into /etc/velociraptor on first start "
    "(DIFFERENCE 4 in stacks/soc/compose.yaml)"
)
# Wazuh 5.0, on scratch only until odin's cutover (ADR-0219). Each image starts
# as root, resolves its credentials and certificates, and drops to uid 101 with
# setpriv, which is why CHOWN, SETGID and SETUID are added back.
_WAZUH5_ROOT = (
    "the 5.0 image starts as root to read its credentials secret and certificates, "
    "then runs the service as uid 101 (setpriv); measured 2026-12-17, see the comment "
    "above the Wazuh services in stacks/scratch/compose.yaml (ADR-0219)"
)
HARDENING_EXEMPT: dict[tuple[str, str], dict[str, str]] = {
    ("soc", "wazuh.indexer"): {"read_only": _INDEXER_RO},
    ("scratch", "wazuh.indexer"): {
        "read_only": (
            "the 5.0 start script writes config/ (the keystore and the security config "
            "the credentials resolve into) and /var/log/wazuh-indexer; see stacks/scratch"
        ),
        "root": _WAZUH5_ROOT,
    },
    ("soc", "wazuh.manager"): {"read_only": _MANAGER_RO},
    ("scratch", "wazuh.manager"): {
        "read_only": "the 5.0 daemons write /etc/wazuh-manager and /var/wazuh-manager; see stacks/scratch",
        "root": _WAZUH5_ROOT,
    },
    ("scratch", "wazuh.dashboard"): {"root": _WAZUH5_ROOT},
    ("soc", "velociraptor"): {"read_only": _VELOCIRAPTOR_RO},
    ("scratch", "velociraptor"): {"read_only": _VELOCIRAPTOR_RO + ", which this copies"},
    ("sensitive", "paperless"): {
        "read_only": (
            "OCR renders every page under /tmp, and a tmpfs there is charged to the "
            "cgroup's memory, so a long scan would be an OOM kill (DIFFERENCE 11 in "
            "stacks/sensitive/compose.yaml)"
        )
    },
    ("observability", "speedtest-tracker"): {
        "read_only": (
            "a linuxserver s6-overlay image: s6 starts as root, chowns /config and writes "
            "/run at start (the comment above it); not measured read-only"
        )
    },
    ("bloodhound", "bloodhound"): {
        "root": (
            "the image's SharpHound collectors are readable by root only, and the operator "
            "chose uid 0 over fetching SharpHound separately: no capabilities, a read-only "
            "root and no-new-privileges (the comment above it in stacks/bloodhound/compose.yaml)"
        )
    },
}

# The root half, from the first --probe run (2026-11-29): every long-running
# service whose image runs as uid 0 and whose compose sets no `user:`. Twenty
# cite the measurement in their stack's comment. The socket proxies and zeek
# had none, so on 2026-11-30 each was booted non-root against a root control:
# the proxies ran non-root and read-only and lost their entries, and zeek could
# not capture, which is now its recorded reason.
_ROOT_OWNED_VOLUMES = (
    "its volume is created root-owned, mode 755, and a non-root process cannot write "
    "it; root with every capability dropped writes only what it owns (the DIFFERENCE 2 "
    "argument in stacks/sensitive/compose.yaml, measured per service in the comment above it)"
)
_ROOT_EXEMPT: dict[tuple[str, str], str] = {
    **{
        (stack, "alloy"): (
            "uid 0 with every capability dropped, so root is held to file permissions and "
            "reads the logs through LOG_READ_GID (#188, measured 2026-08-31 on the estate's "
            "Alloy; see the comment above it in stacks/observability/compose.yaml)"
        )
        for stack in ("analyst", "bloodhound", "lab", "observability", "sensor", "soc")
    },
    **{
        (stack, "wazuh.manager"): (
            "s6-overlay's /init and the manager's daemons run as root, measured (#845); see "
            "the comment above it in stacks/soc/compose.yaml"
        )
        for stack in ("soc",)
    },
    **{
        (stack, "velociraptor"): (
            "the entrypoint writes the generated config and the datastore, both root-owned on "
            "first use, and a numeric user cannot (DIFFERENCE 4 in stacks/soc/compose.yaml)"
        )
        for stack in ("soc", "scratch")
    },
    ("observability", "speedtest-tracker"): (
        "s6-overlay must start as root, chowns /config and drops every process to PUID (the comment above it)"
    ),
    ("sensor", "zeek"): (
        "packet capture. MEASURED 2026-11-30 on the pinned image: as 65534 with NET_RAW and "
        "NET_ADMIN added, pcap_activate fails with 'socket: Operation not permitted', because "
        "Docker gives a non-root user no effective capabilities and no-new-privileges stops "
        "file capabilities; as root with every other capability dropped it captures"
    ),
    ("sensitive", "caddy"): _ROOT_OWNED_VOLUMES,
    ("wiki", "caddy"): (
        "as a non-root uid with no-new-privileges the exec is refused, so it runs as root "
        "with every capability but NET_BIND_SERVICE dropped (the comment above it)"
    ),
    ("sensitive", "home-assistant"): (
        "s6-overlay v3 must run as PID 1 and starts as root (DIFFERENCE 5 and the comment "
        "above it in stacks/sensitive/compose.yaml)"
    ),
    ("sensitive", "vaultwarden"): _ROOT_OWNED_VOLUMES,
    ("sensitive", "ntfy"): _ROOT_OWNED_VOLUMES,
    ("sensitive", "immich-machine-learning"): _ROOT_OWNED_VOLUMES,
    ("sensitive", "mealie"): _ROOT_OWNED_VOLUMES,
    ("sensitive", "linkding"): (
        "bootstrap.sh runs as root to create the data tree and migrate, then uwsgi drops to "
        "uid 33, with four capabilities each measured by removal (the comment above it)"
    ),
}
for _key, _reason in _ROOT_EXEMPT.items():
    HARDENING_EXEMPT.setdefault(_key, {})["root"] = _reason
ROOT_USERS = {"", "0", "root"}
IMAGE_USER_PROOF = "@config-user"


def runs_as_root(user: str) -> bool:
    """True for a user spec that is uid 0: empty, 0, root, or 0:<gid>."""
    return str(user).strip().split(":")[0] in ROOT_USERS


def _long_running(svc: dict) -> bool:
    return str(svc.get("restart", "no")).split(":")[0] in LONG_RUNNING_RESTARTS


def _exempt_reason(exempt: dict[tuple[str, str], dict[str, str]], stack: str, name: str, rule: str) -> str:
    return str((exempt.get((stack, name)) or {}).get(rule, "")).strip()


def hardening_problems(
    services: dict, stack: str, exempt: dict[tuple[str, str], dict[str, str]] | None = None
) -> list[str]:
    """The static half: cap_drop, read_only, and a compose `user:` that is root.

    `exempt` is HARDENING_EXEMPT unless --self-test hands it a fixture.
    """
    exempt = HARDENING_EXEMPT if exempt is None else exempt
    problems = []
    me = pathlib.Path(__file__).name
    for name, svc in services.items():
        svc = svc or {}
        if not _long_running(svc):
            continue
        if "ALL" not in {str(cap).upper() for cap in svc.get("cap_drop") or []}:
            problems.append(
                f"{name} is long-running but does not set `cap_drop: [ALL]`. Drop "
                f"everything and add back what it needs with cap_add, so what it "
                f"holds is in the file (#845)"
            )
        if not svc.get("read_only") and not _exempt_reason(exempt, stack, name, "read_only"):
            problems.append(
                f"{name} is long-running but does not set `read_only: true`. Set it, "
                f"with a tmpfs for what it writes, or record why not under "
                f"HARDENING_EXEMPT in {me}"
            )
        user = str(svc.get("user", "")).strip()
        if user and runs_as_root(user) and not _exempt_reason(exempt, stack, name, "root"):
            problems.append(
                f"{name} sets `user: {user}`, which is root. Run it as a numeric "
                f"non-root user, or record why not under HARDENING_EXEMPT in {me}"
            )
    return problems


def image_user_targets(
    services: dict, stack: str, exempt: dict[tuple[str, str], dict[str, str]] | None = None
) -> list[tuple[str, str]]:
    """(service, image) pairs whose user only the image can answer, for --probe."""
    exempt = HARDENING_EXEMPT if exempt is None else exempt
    targets = []
    for name, svc in services.items():
        svc = svc or {}
        if not _long_running(svc) or str(svc.get("user", "")).strip():
            continue
        if _exempt_reason(exempt, stack, name, "root") or not svc.get("image"):
            continue
        targets.append((name, str(svc["image"])))
    return targets


def image_config_user(image: str) -> str | None:
    """The image's configured USER, '' for none; None if docker could not say."""
    proc = subprocess.run(
        ["docker", "image", "inspect", "--format", "{{.Config.User}}", image],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.stdout.strip() if proc.returncode == 0 else None


def hardening_exempt_problems(
    exempt: dict[tuple[str, str], dict[str, str]], by_stack: dict[tuple[str, str], dict]
) -> list[str]:
    """HARDENING_EXEMPT entries that no longer hold, given every stack's services.

    The root half can only be called stale statically, when compose now sets a
    non-root `user:`. An exemption whose image has since become non-root by
    itself is not caught here; --probe does not look at exempt services.
    """
    problems = []
    for (stack, name), rules in exempt.items():
        svc = by_stack.get((stack, name))
        where = f"{name} in stacks/{stack}"
        if svc is None:
            problems.append(
                f"HARDENING_EXEMPT names {where}, which does not exist — the reason "
                f"it records has gone with the service"
            )
            continue
        for rule, reason in (rules or {}).items():
            if rule not in HARDENING_RULES:
                problems.append(f"HARDENING_EXEMPT excuses {where} from {rule!r}, which is not a rule")
            elif not str(reason or "").strip():
                problems.append(f"HARDENING_EXEMPT excuses {where} from {rule} with no reason")
            elif rule == "read_only" and svc.get("read_only"):
                problems.append(f"HARDENING_EXEMPT still excuses {where} from read_only, which it now sets")
            elif rule == "root" and str(svc.get("user", "")).strip() and not runs_as_root(str(svc["user"])):
                problems.append(f"HARDENING_EXEMPT still excuses {where} from root, which now sets a non-root user")
    return problems


# scripts/scan-images.sh skips /usr/local/bin/gosu in every repository
# scripts/gosu-skip.txt lists (#995, #980), on the grounds that gosu never runs
# here: the entrypoint calls it only when the container starts as root. That
# holds only while every such service starts as this user, so it is asserted
# rather than assumed. Both read the same file and take the repository the
# same way, the reference less its digest and tag, so they select the same refs.
GOSU_SKIP_FILE = REPO / "scripts/gosu-skip.txt"
GOSU_SKIP_USER = "999:999"


def gosu_skip_repos(path: pathlib.Path = GOSU_SKIP_FILE) -> set[str]:
    """The repositories in scripts/gosu-skip.txt, comments and blanks removed."""
    lines = path.read_text(encoding="utf-8").splitlines()
    return {line.strip() for line in lines if line.strip() and not line.strip().startswith("#")}


def image_repository(image: str) -> str:
    """`repo[:tag][@digest]` to `repo`, as scan-images.sh's `${name%:*}` does."""
    name = image.split("@", 1)[0]
    return name.rsplit(":", 1)[0] if ":" in name.rsplit("/", 1)[-1] else name


def gosu_skip_user_problems(services: dict, repos: set[str] | None = None) -> list[str]:
    """A service whose gosu the scan skips that would start as root and run it.

    `repos` is gosu-skip.txt unless --self-test hands it a fixture.
    """
    repos = gosu_skip_repos() if repos is None else repos
    problems = []
    for name, svc in services.items():
        svc = svc or {}
        repo = image_repository(str(svc.get("image", "")))
        if repo not in repos:
            continue
        user = str(svc.get("user", "")).strip()
        if user != GOSU_SKIP_USER:
            problems.append(
                f"{name} runs {repo} as {user or 'the image default, root'}, "
                f'not `user: "{GOSU_SKIP_USER}"`. scripts/scan-images.sh skips gosu in '
                f"{repo} because gosu never runs when the container starts as "
                f"{GOSU_SKIP_USER}; started any other way it does, and its CVEs would be "
                f"hidden. Set the user, or take {repo} out of scripts/gosu-skip.txt (#995)"
            )
    return problems


def nnp_exempt_problems(exempt: dict[tuple[str, str], str], by_stack: dict[tuple[str, str], dict]) -> list[str]:
    """NNP_EXEMPT entries that no longer hold, given every stack's services.

    Three ways an entry goes wrong, and each one leaves a service without
    no-new-privileges while the guard stays green: it records no reason, its
    service has gone, or its service now sets the option and the entry
    excuses nothing. Split out of cross_stack_problems() so --self-test can
    drive it without the real stacks.
    """
    problems = []
    for (stack, name), reason in exempt.items():
        svc = by_stack.get((stack, name))
        if not str(reason or "").strip():
            problems.append(
                f"NNP_EXEMPT excuses {name} in stacks/{stack} with no reason — "
                f"an exemption is the reason, so a blank one is no exemption"
            )
        if svc is None:
            problems.append(
                f"NNP_EXEMPT names {name} in stacks/{stack}, which does not "
                f"exist — the reason it records has gone with the service"
            )
        elif has_no_new_privileges(svc):
            problems.append(
                f"NNP_EXEMPT still excuses {name} in stacks/{stack}, which now "
                f"sets no-new-privileges — delete the entry"
            )
    return problems


def cross_stack_problems() -> list[str]:
    """Names this file asserts about, checked against every stack at once.

    Both per-file checks had to stop treating "not in this compose file" as a
    defect when a second stack arrived: reload-config.sh skips services a stack
    does not declare, and a stack need not run everything ABSENT_BINARIES
    describes. What must still be true is that each name exists SOMEWHERE — an
    entry naming a service no stack has is a scraper that has silently stopped
    matching, which is the failure this whole file was written for (#80).

    Only answerable with the complete set of stacks, which is why it is its own
    mode rather than something the per-file path could do.
    """
    try:
        listed = subprocess.run(
            [str(REPO / "scripts/stacks.sh"), "--paths"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.split()
    except (OSError, subprocess.CalledProcessError) as exc:
        err = (getattr(exc, "stderr", "") or str(exc)).strip()
        return [f"could not list stacks: {err}"]

    declared: set[str] = set()
    by_stack: dict[tuple[str, str], dict] = {}
    for entry in listed:
        compose_path = REPO / entry / "compose.yaml"
        compose = yaml.safe_load(compose_path.read_text(encoding="utf-8"))
        services = compose.get("services") or {}
        declared |= set(services)
        for name, svc in services.items():
            by_stack[(compose_path.parent.name, name)] = svc or {}

    problems: list[str] = nnp_exempt_problems(NNP_EXEMPT, by_stack)
    problems += hardening_exempt_problems(HARDENING_EXEMPT, by_stack)
    entries, problems_from_parse = reload_entries()
    problems += problems_from_parse
    for name, _port in entries:
        if name not in declared:
            problems.append(
                f"{RELOAD_SCRIPT.name} reloads {name}, which no stack defines — "
                f"it was renamed or removed, and nothing has reloaded it since"
            )
    for name in ABSENT_BINARIES:
        if name not in declared:
            problems.append(
                f"ABSENT_BINARIES names {name}, which no stack defines — the "
                f"claim it stands for has gone with the service"
            )
    return problems


# --- fixtures ---------------------------------------------------------------

# A reference that resolves nowhere. probe_binary's docstring states the rule
# this file lives under — nothing here may ever name an image itself, not even
# a fallback — and the self-test does not get to be the exception. No version
# tag either, and none in the fixture strings below: check_image_pins.py scans
# every tracked file under scripts/, this one included, for a `name/name:N.N`
# pin and would flag it.
SELF_TEST_IMAGE = "example.invalid/self-test"

# What ghcr.io said on 2026-09-21, shortened.
THROTTLED = "toomanyrequests: retry-after: 694.632us, allowed: 44000/minute"

# What it said on 2026-12-22, whole: the same limit without the word.
THROTTLED_BARE = "Error response from daemon: error from registry: retry-after: 972.27µs, allowed: 44000/minute"


def _completed(returncode: int, stdout: str = "", stderr: str = "") -> subprocess.CompletedProcess:
    """What subprocess.run actually returns, not a look-alike.

    The real class, so any attribute the loop grows is supplied by the stdlib
    rather than by whoever wrote the fixture. One limit worth stating: the
    production call passes text=True, so both streams are str and neither is
    ever None. These fixtures only ever pass str, so they would NOT catch
    text=True being dropped — that turns the streams to bytes and makes the
    THROTTLE_RE search raise TypeError rather than miss.
    """
    return subprocess.CompletedProcess(args=["docker"], returncode=returncode, stdout=stdout, stderr=stderr)


def _ensure(
    local: bool = False, attempts: tuple[subprocess.CompletedProcess, ...] = ()
) -> tuple[str | None, int, list[float]]:
    """Drive ensure_image against a fake daemon. -> (result, pulls, pauses).

    Every fixture goes through this one driver, so none can forget to inject
    sleep and quietly spend 85 real seconds inside `make validate`.
    """
    pulls: list[list[str]] = []
    remaining = list(attempts)
    pauses: list[float] = []

    def run(cmd, **kwargs):
        if kwargs.get("check"):
            # The real thing raises here. If ensure_image ever stops passing
            # check=False, this fake stops lying about it.
            raise subprocess.CalledProcessError(1, cmd)
        if cmd[:3] == ["docker", "image", "inspect"]:
            return _completed(0 if local else 1)
        if cmd[:2] == ["docker", "pull"]:
            pulls.append(cmd)
            if not remaining:
                # Said plainly, because the shape this catches is a retry that
                # has started retrying things it must report at once — drop the
                # THROTTLE_RE guard and fixture 5 lands here. An IndexError
                # off the end of the list would be true but would not say so.
                raise AssertionError(
                    f"ensure_image pulled {len(pulls)} time(s) for "
                    f"{len(attempts)} fixture attempt(s) — it retried something "
                    f"it should have reported on the first attempt"
                )
            return remaining.pop(0)
        raise AssertionError(f"ensure_image ran an unexpected command: {cmd}")

    result = ensure_image(SELF_TEST_IMAGE, run=run, sleep=pauses.append)
    return result, len(pulls), pauses


def self_test() -> int:
    failed = 0

    def check(name: str, expected: object, got: object) -> None:
        nonlocal failed
        if got == expected:
            print(f"{GREEN}  PASS{OFF} {name}")
        else:
            print(f"{RED}  FAIL{OFF} {name}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    # 1. An image already on the host is not pulled at all. The registry is not
    #    asked a question it has already answered, which is the only reason a
    #    throttled run can ever recover on a warm runner.
    check("a local image is never pulled", (None, 0, []), _ensure(local=True))

    # 2. The ordinary case: one attempt, no pause. A loop that slept on success
    #    would add 85 s to every image in every stack.
    check("a clean pull neither retries nor sleeps", (None, 1, []), _ensure(attempts=(_completed(0),)))

    # 3. THE POINT. ghcr.io throttles a runner's shared egress by the minute, so
    #    one refusal is not a verdict on the healthcheck the pull exists to
    #    probe. A throttled first attempt followed by a clean second is a
    #    success, and it costs exactly one pause.
    check(
        "one toomanyrequests then success is a success",
        (None, 2, [5]),
        _ensure(attempts=(_completed(1, stderr=THROTTLED), _completed(0))),
    )

    #    ghcr.io's other wording of the same limit, which has no
    #    `toomanyrequests` in it and failed an unrelated PR on 2026-12-22.
    check(
        "a throttle without the word toomanyrequests is retried too",
        (None, 2, [5]),
        _ensure(attempts=(_completed(1, stderr=THROTTLED_BARE), _completed(0))),
    )

    # 4. 2026-09-21, the run #602 is about: every attempt throttled. Four
    #    attempts, three pauses — nothing sleeps after the last — on the 5/20/60
    #    the constant declares. Read this as the retry's cost and shape, NOT as
    #    "85 s is enough": it was not, that day. What made the pulls stop being
    #    throttled is the ghcr.io login in ci.yml. This pins that the retry
    #    spends a bounded amount of CI time and then reports rather than hangs.
    #
    #    The literal 5/20/60, not list(PULL_RETRY_PAUSES) — asserting the
    #    constant against itself would pass for any value. Shortening the budget
    #    should mean changing this line and saying why in the diff.
    exhausted = _ensure(attempts=tuple(_completed(1, stderr=THROTTLED) for _ in range(4)))
    check("four throttled attempts pause 5, 20 and 60 and then stop", (4, [5, 20, 60]), (exhausted[1], exhausted[2]))
    check("an exhausted retry reports what the registry last said", THROTTLED, exhausted[0])

    # 5. THE OTHER HALF, and the one a naive retry gets wrong: a bad digest or a
    #    missing tag is reported on the FIRST attempt with no pause at all.
    #    Waiting 85 s to re-learn that a manifest does not exist is 85 s of CI
    #    spent on an answer that cannot change.
    unknown = "Error response from daemon: manifest unknown"
    check(
        "a non-throttle failure is reported without waiting",
        (unknown, 1, []),
        _ensure(attempts=(_completed(1, stderr=unknown),)),
    )

    #    Nor is half of the bare wording enough: a retry-after with no rate
    #    beside it, or a rate with no retry-after, is some other error.
    for half in ("error from registry: retry-after: 30s", "error from registry: denied, allowed: 5/minute"):
        check(f"not a throttle: {half}", (half, 1, []), _ensure(attempts=(_completed(1, stderr=half),)))

    # 6. The registry's casing is the registry's business. The match is on the
    #    output in any case, so a day when ghcr.io shouts is still a retry.
    check(
        "TOOMANYREQUESTS in any casing still retries",
        (None, 2, [5]),
        _ensure(attempts=(_completed(1, stderr="TOOMANYREQUESTS: Too Many Requests"), _completed(0))),
    )

    # 7. The LAST line. docker pull leads with a summary and ends with the
    #    diagnostic, so reporting the first line would report the summary.
    check(
        "a multi-line failure reports its last line",
        "denied: permission denied",
        _ensure(attempts=(_completed(1, stderr="Error response from daemon:\ndenied: permission denied"),))[0],
    )

    # 8. A failure that says nothing is not assumed to be a throttle, and the
    #    caller never prints "could not pull X: " with nothing after the colon.
    check(
        "a silent failure falls back to the exit code",
        ("docker pull exited 7", 1, []),
        _ensure(attempts=(_completed(7),)),
    )

    # 9. docker has put its diagnostic on stdout before, so the throttle is
    #    looked for there too when stderr is empty.
    check(
        "the registry's wording is read from stdout as well",
        (None, 2, [5]),
        _ensure(attempts=(_completed(1, stdout=THROTTLED), _completed(0))),
    )

    # 10. The constant's own comment claims 85 s in all. This is the only thing
    #     holding that prose to the number.
    check("the retry budget is the 85 s the constant claims", 85, sum(PULL_RETRY_PAUSES))

    # --- the proof cache ---------------------------------------------------
    #
    # Every one of these is a claim about when a proof may be REUSED. The
    # failure mode they exist for is silent and one-directional: a cache that
    # is trusted too readily makes this step print its green line having probed
    # nothing, which is the state --probe exists to eliminate (#79). Prefer
    # re-proving to trusting, everywhere below.
    digest = "example.invalid/self-test@sha256:" + "1" * 64
    tagged = "example.invalid/self-test:tag"

    # 12. THE SAFETY ARGUMENT, in one line. A digest names bytes that cannot
    #     change; a tag can be moved under you between two runs. Only the first
    #     may ever be cached, and everything below rests on this.
    check("a digest-pinned reference is cacheable", True, is_digest_pinned(digest))
    check("a tagged reference is not", False, is_digest_pinned(tagged))

    with tempfile.TemporaryDirectory() as tmp:
        cache = pathlib.Path(tmp) / "proofs.txt"

        # 13. No cache is not an error and not an empty proof — it is no proofs,
        #     so everything is proved again.
        check("a missing cache holds nothing", set(), load_proofs(cache))
        check("no cache path at all holds nothing", set(), load_proofs(None))

        # 14. The round trip. Written by one run, read by the next.
        entries = {(digest, "wget", ""), (digest, "/bin/sh", "10001:10001")}
        save_proofs(cache, entries)
        check("proofs survive a save and load", entries, load_proofs(cache))

        # 15. A tagged reference is refused on the way IN as well as on the way
        #     out, so a cache file cannot carry one even if hand-edited.
        save_proofs(cache, entries | {(tagged, "wget", "")})
        check("a tagged reference is not written", entries, load_proofs(cache))

        # 16. THE ONE THAT MATTERS MOST. A proof is a statement this file made;
        #     change this file and the statement is void. Without this, editing
        #     probe_binary would leave every stale verdict in place and the next
        #     run would prove nothing while reporting success.
        save_proofs(cache, entries)
        poisoned = cache.read_text(encoding="utf-8").replace(prober_sha256(), "0" * 64)
        cache.write_text(poisoned, encoding="utf-8")
        check("a proof made by a different prober is discarded", set(), load_proofs(cache))

        # 17. Anything unreadable is no proofs rather than an exception. A cache
        #     is an optimisation; a corrupt one must cost a slow run, never a
        #     crash and never a skipped probe.
        cache.write_text("not a proof cache at all\n", encoding="utf-8")
        check("a file with the wrong header holds nothing", set(), load_proofs(cache))
        cache.write_text(
            f"{PROOF_CACHE_HEADER}\n{PROOF_CACHE_LOGIC}{prober_sha256()}\ngarbage\twith\ttoo\tmany\tfields\n\n",
            encoding="utf-8",
        )
        check("a malformed row is dropped, not fatal", set(), load_proofs(cache))

        # 18. A directory that does not exist yet is created rather than losing
        #     the run's proofs — actions/cache restores into a path that may not
        #     be there on the first run of a branch.
        nested = pathlib.Path(tmp) / "a" / "b" / "proofs.txt"
        save_proofs(nested, entries)
        check("a cache in a missing directory is still written", entries, load_proofs(nested))

    # 19-22. The socket guard (#836). A bare mount fails, :ro or not, and in
    #        the long form too; the proxy's own mount, by image, passes.
    # Built from the prefix the check matches on, not written out: a pinned
    # image string here is a pin outside compose.yaml, which
    # check_image_pins.py rightly refuses.
    proxy = SOCKET_PROXY_IMAGE + "fixture"
    check(
        "a bare socket mount is root, even :ro",
        1,
        len(socket_mount_problems({"alloy": {"volumes": ["/var/run/docker.sock:/var/run/docker.sock:ro"]}})),
    )
    check(
        "the long form is the same mount",
        1,
        len(
            socket_mount_problems(
                {
                    "alloy": {
                        "volumes": [
                            {
                                "type": "bind",
                                "source": "/var/run/docker.sock",
                                "target": "/var/run/docker.sock",
                                "read_only": True,
                            }
                        ]
                    }
                }
            )
        ),
    )
    check(
        "the proxy may hold it, whatever it is called",
        0,
        len(
            socket_mount_problems(
                {"anything": {"image": proxy, "volumes": ["/var/run/docker.sock:/var/run/docker.sock:ro"]}}
            )
        ),
    )
    check(
        "another path that only mentions docker is fine",
        0,
        len(socket_mount_problems({"alloy": {"volumes": ["/var/lib/docker/containers:/c:ro"]}})),
    )
    check(
        "/run/docker.sock is the same socket",
        1,
        len(socket_mount_problems({"alloy": {"volumes": ["/run/docker.sock:/var/run/docker.sock:ro"]}})),
    )
    check(
        "/run/docker.sock in the long form too",
        1,
        len(
            socket_mount_problems(
                {
                    "alloy": {
                        "volumes": [{"type": "bind", "source": "/run/docker.sock", "target": "/var/run/docker.sock"}]
                    }
                }
            )
        ),
    )
    check(
        "mounting /run carries the socket along",
        1,
        len(socket_mount_problems({"alloy": {"volumes": ["/run:/host/run:ro"]}})),
    )
    check(
        "the host's / without /run masked reaches the socket",
        1,
        len(socket_mount_problems({"alloy": {"volumes": ["/:/rootfs:ro"]}})),
    )
    check(
        "the host's / with <target>/run masked is fine",
        0,
        len(socket_mount_problems({"alloy": {"volumes": ["/:/rootfs:ro"], "tmpfs": ["/rootfs/run:size=64k"]}})),
    )
    check(
        "a mask at the wrong path does not count",
        1,
        len(socket_mount_problems({"alloy": {"volumes": ["/:/rootfs:ro"], "tmpfs": ["/run:size=64k"]}})),
    )

    # 22a-22e. The proxy runs the repository's HAProxy config, not the image's
    #          (Tecnativa/docker-socket-proxy#182). Both the directory mount,
    #          read-only, and the command are required.
    here = REPO / "stacks/lab/compose.yaml"
    good = {
        "image": proxy,
        "volumes": [
            "/var/run/docker.sock:/var/run/docker.sock:ro",
            f"../observability/docker-socket-proxy:{SOCKET_PROXY_CONFIG_TARGET}:ro",
        ],
        "command": list(SOCKET_PROXY_COMMAND),
    }
    check("a proxy on the repository's config passes", [], socket_proxy_config_problems(here, {"p": good}))
    check(
        "a proxy without the mount runs the image's template",
        1,
        len(socket_proxy_config_problems(here, {"p": {**good, "volumes": good["volumes"][:1]}})),
    )
    check(
        "a proxy without the command ignores the mount",
        1,
        len(socket_proxy_config_problems(here, {"p": {k: v for k, v in good.items() if k != "command"}})),
    )
    check(
        "a read-write config mount fails",
        1,
        len(
            socket_proxy_config_problems(
                here,
                {"p": {**good, "volumes": [good["volumes"][0], good["volumes"][1].removesuffix(":ro")]}},
            )
        ),
    )
    check(
        "the config from anywhere else fails",
        1,
        len(
            socket_proxy_config_problems(
                here, {"p": {**good, "volumes": [good["volumes"][0], f"./proxy:{SOCKET_PROXY_CONFIG_TARGET}:ro"]}}
            )
        ),
    )

    # 22f-22n. The proxy shares a network with Alloy and nothing else. The
    #          first fixture is soc as it stood until 2026-12-21: one network
    #          for everything, the proxy included.
    alloy = {"image": "grafana/alloy:fixture", "networks": ["soc", "socket-proxy"]}
    isolated = {"docker-socket-proxy": {"image": proxy, "networks": ["socket-proxy"]}, "alloy": alloy}
    check(
        "a proxy on the stack's one network is reachable by everything on it",
        ["wazuh.indexer shares network:soc with docker-socket-proxy"],
        [
            p.split(", the Docker")[0]
            for p in socket_proxy_network_problems(
                {
                    "docker-socket-proxy": {"image": proxy, "networks": ["soc"]},
                    "alloy": {**alloy, "networks": ["soc"]},
                    "wazuh.indexer": {"networks": ["soc"]},
                }
            )
        ],
    )
    check(
        "a proxy alone with Alloy passes",
        [],
        socket_proxy_network_problems({**isolated, "wazuh.indexer": {"networks": ["soc"]}}),
    )
    check(
        "the mapping form of networks is the same membership",
        1,
        len(socket_proxy_network_problems({**isolated, "x": {"networks": {"socket-proxy": {"aliases": ["y"]}}}})),
    )
    check(
        "no networks key is compose's default, shared with a proxy that has none",
        1,
        len(
            socket_proxy_network_problems(
                {"docker-socket-proxy": {"image": proxy}, "alloy": {**alloy, "networks": None}, "x": {}}
            )
        ),
    )
    check(
        "another image named alloy is not the collector",
        1,
        len(
            socket_proxy_network_problems(
                {**isolated, "alloy": {"image": "example.invalid/alloy", "networks": ["socket-proxy"]}}
            )
        ),
    )
    check(
        "a second Alloy under another name is not the collector either",
        1,
        len(socket_proxy_network_problems({**isolated, "ingest-relay": {**alloy, "networks": ["socket-proxy"]}})),
    )
    check(
        "joining the proxy's namespace is sharing its network",
        1,
        len(socket_proxy_network_problems({**isolated, "x": {"network_mode": "service:docker-socket-proxy"}})),
    )
    check(
        "a proxy on the host's network is reachable from everywhere",
        1,
        len(socket_proxy_network_problems({"p": {"image": proxy, "network_mode": "host"}, "alloy": alloy})),
    )
    check(
        "a host-network service does not share a bridge with the proxy",
        [],
        socket_proxy_network_problems({**isolated, "zeek": {"network_mode": "host"}}),
    )

    # 23-28. The no-new-privileges guard (#845). Keyed on the restart policy,
    #        so a profile is no way past it and a one-shot tool is not caught.
    nnp = ["no-new-privileges:true"]
    fixture_exempt = {("observability", "renderer"): "a fixture reason"}
    check(
        "a long-runner without no-new-privileges fails",
        1,
        len(privilege_problems({"loki": {"restart": "unless-stopped"}}, "lab", {})),
    )
    check(
        "a profile does not excuse a long-runner",
        1,
        len(privilege_problems({"renderer": {"restart": "unless-stopped", "profiles": ["capture"]}}, "lab", {})),
    )
    check(
        "a one-shot with no restart policy is not long-running",
        0,
        len(privilege_problems({"gitleaks": {"profiles": ["scan"]}}, "observability", {})),
    )
    check(
        "an NNP_EXEMPT entry is honoured for its own stack",
        0,
        len(privilege_problems({"renderer": {"restart": "unless-stopped"}}, "observability", fixture_exempt)),
    )
    check(
        "an NNP_EXEMPT entry does not leak to another stack",
        1,
        len(privilege_problems({"renderer": {"restart": "unless-stopped"}}, "lab", fixture_exempt)),
    )
    check(
        "both spellings of the option count",
        0,
        len(
            privilege_problems(
                {
                    "a": {"restart": "always", "security_opt": nnp},
                    "b": {"restart": "on-failure:3", "security_opt": ["no-new-privileges"]},
                    "c": {"restart": "always", "security_opt": ["no-new-privileges=true"]},
                },
                "lab",
                {},
            )
        ),
    )

    # 29-33. NNP_EXEMPT itself (#845 review). Each stale shape leaves a
    #        service without the option while the guard stays green.
    long_runner = {"restart": "unless-stopped"}
    check(
        "a reasoned exemption for a service that exists is fine",
        0,
        len(nnp_exempt_problems({("s", "a"): "measured: it needs X"}, {("s", "a"): long_runner})),
    )
    check("a blank reason is rejected", 1, len(nnp_exempt_problems({("s", "a"): "  "}, {("s", "a"): long_runner})))
    check("an exemption for a service that is gone is stale", 1, len(nnp_exempt_problems({("s", "gone"): "why"}, {})))
    check(
        "an exemption for a service that now sets the option is stale",
        1,
        len(nnp_exempt_problems({("s", "a"): "why"}, {("s", "a"): {**long_runner, "security_opt": nnp}})),
    )
    check("the real NNP_EXEMPT has a reason for every entry", True, all(str(r).strip() for r in NNP_EXEMPT.values()))

    # 34-41. A listed repository starts as 999:999, the condition
    #        scan-images.sh's gosu skip stands on (#995, #980). The fixture list
    #        stands in for gosu-skip.txt; the last two read the real one.
    listed = {"postgres", "ghcr.io/immich-app/postgres"}
    pg = "postgres:18.6@sha256:" + "0" * 64
    immich = "ghcr.io/immich-app/postgres:17-vectorchord0.4.3@sha256:" + "0" * 64
    check(
        "postgres as 999:999 passes", 0, len(gosu_skip_user_problems({"db": {"image": pg, "user": "999:999"}}, listed))
    )
    check("postgres with no user starts as root", 1, len(gosu_skip_user_problems({"db": {"image": pg}}, listed)))
    check(
        "postgres as another user fails",
        1,
        len(gosu_skip_user_problems({"db": {"image": pg, "user": "70:70"}}, listed)),
    )
    check(
        "a second listed repository is held to it too",
        1,
        len(gosu_skip_user_problems({"db": {"image": immich}}, listed)),
    )
    check(
        "an unlisted image that only contains the word is not held to it",
        0,
        len(gosu_skip_user_problems({"db": {"image": "ghcr.io/example/postgres:17"}}, listed)),
    )
    check(
        "a registry port is not taken for a tag",
        "registry:5000/postgres",
        image_repository("registry:5000/postgres:17"),
    )
    check("gosu-skip.txt lists the official image", True, "postgres" in gosu_skip_repos())
    check(
        "gosu-skip.txt's entries carry no tag or digest",
        True,
        all(image_repository(r) == r and "@" not in r for r in gosu_skip_repos()),
    )
    check(
        "a listed registry with a port is its own repository",
        "registry:5000/postgres",
        image_repository("registry:5000/postgres"),
    )
    check(
        "and so is one pinned by digest alone",
        "registry:5000/postgres",
        image_repository("registry:5000/postgres@sha256:" + "0" * 64),
    )

    # Hardening: cap_drop, read_only and the user (HARDENING_EXEMPT). The
    # fixtures pass their own table, so they do not depend on the real one.
    hard = {"restart": "unless-stopped", "cap_drop": ["ALL"], "read_only": True, "user": "65534:65534"}
    ro_exempt = {("s", "a"): {"read_only": "measured: it writes /etc"}}
    check("a fully hardened long-runner passes", 0, len(hardening_problems({"a": hard}, "s", {})))
    check(
        "a long-runner without cap_drop ALL fails",
        1,
        len(hardening_problems({"a": {**hard, "cap_drop": ["NET_RAW"]}}, "s", {})),
    )
    check(
        "cap_drop is matched in either case", 0, len(hardening_problems({"a": {**hard, "cap_drop": ["all"]}}, "s", {}))
    )
    check(
        "a long-runner without read_only fails",
        1,
        len(hardening_problems({"a": {**hard, "read_only": False}}, "s", {})),
    )
    check(
        "a read_only exemption is honoured for its own stack",
        0,
        len(hardening_problems({"a": {**hard, "read_only": False}}, "s", ro_exempt)),
    )
    check(
        "and does not leak to another stack",
        1,
        len(hardening_problems({"a": {**hard, "read_only": False}}, "t", ro_exempt)),
    )
    check(
        "a read_only exemption does not excuse root",
        1,
        len(hardening_problems({"a": {**hard, "read_only": False, "user": "0:0"}}, "s", ro_exempt)),
    )
    check("user: root fails statically", 1, len(hardening_problems({"a": {**hard, "user": "root"}}, "s", {})))
    check(
        "a one-shot is not held to any of it",
        0,
        len(hardening_problems({"a": {"profiles": ["scan"]}}, "s", {})),
    )
    check("uid 0 with a group is root", True, runs_as_root("0:1000"))
    check("no USER at all is root", True, runs_as_root(""))
    check("a named non-root user is not root", False, runs_as_root("grafana"))
    no_user = {k: v for k, v in hard.items() if k != "user"}
    check(
        "a long-runner with no user: is left to the image",
        [("a", "img@sha256:0")],
        image_user_targets({"a": {**no_user, "image": "img@sha256:0"}}, "s", {}),
    )
    check(
        "a root exemption takes it off the image list",
        [],
        image_user_targets({"a": {**no_user, "image": "img"}}, "s", {("s", "a"): {"root": "why"}}),
    )
    check("a compose user: means no image lookup", [], image_user_targets({"a": {**hard, "image": "img"}}, "s", {}))
    by = {("s", "a"): {**hard, "read_only": False}}
    check("a reasoned hardening exemption is fine", 0, len(hardening_exempt_problems(ro_exempt, by)))
    check(
        "a hardening exemption for a gone service is stale",
        1,
        len(hardening_exempt_problems({("s", "gone"): {"read_only": "why"}}, by)),
    )
    check(
        "a read_only exemption for a service that now sets it is stale",
        1,
        len(hardening_exempt_problems(ro_exempt, {("s", "a"): hard})),
    )
    check(
        "a root exemption for a service that now sets a non-root user is stale",
        1,
        len(hardening_exempt_problems({("s", "a"): {"root": "why"}}, {("s", "a"): hard})),
    )
    check(
        "an unknown rule and a blank reason are both rejected",
        2,
        len(hardening_exempt_problems({("s", "a"): {"readonly": "typo", "root": " "}}, by)),
    )
    check(
        "the real HARDENING_EXEMPT names only known rules, each with a reason",
        True,
        all(
            r in HARDENING_RULES and str(why).strip() for rules in HARDENING_EXEMPT.values() for r, why in rules.items()
        ),
    )
    return failed


def main() -> int:
    argv = sys.argv[1:]
    if "--self-test" in argv:
        if argv != ["--self-test"]:
            print("--self-test takes nothing else", file=sys.stderr)
            return 1
        return self_test()
    probe = "--probe" in argv
    argv = [arg for arg in argv if arg != "--probe"]

    proof_cache: pathlib.Path | None = None
    if "--proof-cache" in argv:
        at = argv.index("--proof-cache")
        if at + 1 >= len(argv):
            print("--proof-cache needs a path", file=sys.stderr)
            return 1
        proof_cache = pathlib.Path(argv[at + 1])
        del argv[at : at + 2]
        if not probe:
            # The cache records what --probe proved. Accepting it without
            # --probe would write an empty file over a good one and look like a
            # cache miss next run.
            print("--proof-cache needs --probe", file=sys.stderr)
            return 1

    if "--cross-stack" in argv:
        argv = [arg for arg in argv if arg != "--cross-stack"]
        if argv:
            print("--cross-stack takes no compose file", file=sys.stderr)
            return 1
        problems = cross_stack_problems()
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        if problems:
            return 1
        print("cross-stack OK — every reloaded and claimed service exists in some stack")
        return 0
    if argv and argv[0].startswith("-"):
        print(f"unknown option {argv[0]}", file=sys.stderr)
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 1

    path = pathlib.Path(argv[0]) if argv else DEFAULT
    if not path.exists():
        print(f"no compose file at {path}", file=sys.stderr)
        return 1

    compose = yaml.safe_load(path.read_text(encoding="utf-8"))
    services = compose.get("services") or {}
    problems: list[str] = []

    problems += bind_source_problems(path, services)
    problems += socket_mount_problems(services)
    problems += socket_proxy_config_problems(path, services)
    problems += socket_proxy_network_problems(services)
    problems += privilege_problems(services, path.resolve().parent.name)
    problems += hardening_problems(services, path.resolve().parent.name)
    problems += gosu_skip_user_problems(services)

    for name, svc in services.items():
        svc = svc or {}
        depends = svc.get("depends_on")
        if not isinstance(depends, dict):
            continue

        for target, cfg in depends.items():
            condition = cfg.get("condition") if isinstance(cfg, dict) else cfg
            if condition != "service_healthy":
                continue

            target_svc = services.get(target)
            if target_svc is None:
                problems.append(f"{name} depends on {target}, which is not defined in this file")
            elif not target_svc.get("healthcheck"):
                problems.append(
                    f"{name} waits for {target} to become healthy, but {target} "
                    f"declares no healthcheck — it can never report healthy, so "
                    f"{name} will hang forever"
                )

    # The reload script's copy of these ports, checked against the originals.
    # Runs for EVERY stack now, not just the default one: it is scoped to the
    # entries this file declares, so it is meaningful against any of them. The
    # matching "no stack declares this entry at all" half is --cross-stack
    # above, which is the only mode that looks at every stack at once.
    problems += reload_probe_problems(services, path.name)

    # Every healthcheck the compose file declares, decoded to the one binary the
    # image has to contain for it to run at all. Profiles are deliberately not
    # filtered (unlike check_docs.py's compose_services): the set to check is
    # defined by declaring a healthcheck, not by being started.
    targets: list[tuple[str, str, str, str | None]] = []
    for name, svc in services.items():
        svc = svc or {}
        check = svc.get("healthcheck")
        if not isinstance(check, dict) or check.get("disable"):
            continue

        binary, reason = healthcheck_binary(check.get("test"))
        if reason:
            problems.append(f"{name}: {reason} — a healthcheck docker cannot run leaves {name} 'starting' forever")
            continue
        if binary is None:
            continue

        image = str(svc.get("image", ""))
        if not image:
            problems.append(
                f"{name} declares a healthcheck but no image: — there is "
                f"nothing to run {binary!r} inside, and an image must come from "
                f"this file (see scripts/check_image_pins.py)"
            )
            continue
        if looks_distroless(image):
            problems.append(
                f"{name} has a healthcheck exec'ing {binary!r}, but {image} "
                f"names a base with no shell and no userland — the probe can "
                f"never run, so {name} stays 'starting' forever"
            )
            continue

        user = str(svc.get("user", ""))
        targets.append((name, image, binary, user if NUMERIC_USER.fullmatch(user) else None))

    # The inverse: binaries compose.yaml claims are absent, which is why the
    # service in question has no healthcheck at all. Checked in both directions
    # so the claim cannot rot — an unknown service name catches a rename, and a
    # service that has since gained a healthcheck catches the contradiction.
    claims: list[tuple[str, str, str, str | None]] = []
    for name, binaries in ABSENT_BINARIES.items():
        svc = services.get(name)
        if svc is None:
            # Not a defect for THIS file. ABSENT_BINARIES is a claim about
            # images across the repository, and a stack is allowed not to run
            # the service it names — `loki` happens to be in both stacks today,
            # but nothing says the next one must be. The rename-or-removal
            # catch this message existed for now lives in --cross-stack, which
            # is the only mode that can tell "absent from this stack" from
            # "absent from every stack".
            continue
        svc = svc or {}
        if svc.get("healthcheck"):
            problems.append(
                f"{name} declares a healthcheck, but ABSENT_BINARIES still says "
                f"its image cannot run {' or '.join(binaries)} — one of the two is "
                f"wrong, and the healthcheck is the half that hangs the stack"
            )
            continue
        image = str(svc.get("image", ""))
        if not image:
            problems.append(f"ABSENT_BINARIES names {name}, which has no image:")
            continue
        user = str(svc.get("user", ""))
        user = user if NUMERIC_USER.fullmatch(user) else None
        claims += [(name, image, binary, user) for binary in binaries]

    probed = 0
    images: set[str] = set()
    elapsed = 0.0
    if probe:
        unavailable = docker_unavailable()
        if unavailable:
            print(unavailable, file=sys.stderr)
            return 1

        started = time.monotonic()

        # A proof is (image, binary, user) — the exact question probe_binary
        # answers. `held` is what a previous run established about references
        # that cannot have changed since; see the proof cache notes above.
        held = load_proofs(proof_cache)
        proven = set(held)

        def already_proved(image: str, binary: str, user: str | None) -> bool:
            return proof_cache is not None and is_digest_pinned(image) and (image, binary, user or "") in held

        # Only images with something still to prove are worth pulling. On a diff
        # that moved no pin this is empty, and the step touches no registry at
        # all — which is the whole point (#602).
        # The image's own USER, for a long-running service with no `user:`
        # (see HARDENING_EXEMPT). A digest-pinned image's config cannot change,
        # so the answer is a proof like the binaries': (image, the sentinel, the
        # user it reported).
        user_targets = image_user_targets(services, path.resolve().parent.name)
        held_user = {image: user for image, binary, user in held if binary == IMAGE_USER_PROOF}

        def user_known(image: str) -> bool:
            return proof_cache is not None and is_digest_pinned(image) and image in held_user

        images = {image for _, image, _, _ in targets + claims} | {image for _, image in user_targets}
        needed = {image for name, image, binary, user in targets + claims if not already_proved(image, binary, user)}
        needed |= {image for _, image in user_targets if not user_known(image)}
        carried = len(images) - len(needed)
        if carried:
            note(f"{carried} of {len(images)} image(s) already proved at this digest — not pulled")
        pulled: dict[str, str | None] = {}
        for image in sorted(needed):
            pulled[image] = ensure_image(image)

        for name, image, binary, user in targets:
            if already_proved(image, binary, user):
                continue
            failure = pulled[image]
            if failure:
                problems.append(f"could not pull {image} to probe {name}'s healthcheck: {failure}")
                continue
            verdict, detail = probe_binary(image, binary, user)
            probed += 1
            if verdict == "present":
                proven.add((image, binary, user or ""))
                note(f"{name}: {binary} present in {image}")
            elif verdict == "absent":
                problems.append(
                    f"{name} has a healthcheck exec'ing {binary!r}, but it is "
                    f"not in {image} — the runtime said {detail!r}. The probe "
                    f"can never run, so {name} would sit 'starting' forever and "
                    f"anything waiting on it via service_healthy would hang"
                )
            elif verdict == "unusable":
                problems.append(
                    f"{name}'s healthcheck binary {binary!r} is in {image} but "
                    f"cannot be executed as {user or 'the image default user'} "
                    f"— {detail} — which fails exactly as an absent one does"
                )
            else:
                problems.append(
                    f"could not tell whether {binary!r} exists in {image} for "
                    f"{name} ({detail}) — unverified, which is the state this "
                    f"probe exists to eliminate"
                )

        for name, image, binary, user in claims:
            if already_proved(image, binary, user):
                continue
            failure = pulled[image]
            if failure:
                problems.append(f"could not pull {image} to check {name} still has no {binary}: {failure}")
                continue
            verdict, detail = probe_binary(image, binary, user)
            probed += 1
            if verdict == "absent":
                proven.add((image, binary, user or ""))
                note(f"{name}: {binary} absent from {image}, as compose.yaml says")
            elif verdict in ("present", "unusable"):
                problems.append(
                    f"{image} contains {binary!r}, which {path.name} says it "
                    f"does not — that claim is why {name} has no healthcheck, "
                    f"and why the services behind it wait with service_started. "
                    f"Either the image changed base or the comment is wrong: "
                    f"give {name} a healthcheck and drop it from ABSENT_BINARIES"
                )
            else:
                problems.append(
                    f"could not tell whether {binary!r} exists in {image} for "
                    f"{name} ({detail}) — unverified, which is the state this "
                    f"probe exists to eliminate"
                )
        for name, image in user_targets:
            if user_known(image):
                image_user: str | None = held_user[image]
            elif pulled.get(image):
                problems.append(f"could not pull {image} to read {name}'s user: {pulled[image]}")
                continue
            else:
                image_user = image_config_user(image)
                if image_user is None:
                    problems.append(f"could not read the configured user of {image} for {name}")
                    continue
                proven.add((image, IMAGE_USER_PROOF, image_user))
            if runs_as_root(image_user):
                problems.append(
                    f"{name} sets no `user:`, and {image} runs as "
                    f"{image_user or 'root (no USER)'}. Set a numeric non-root "
                    f"user, or record why not under HARDENING_EXEMPT in "
                    f"{pathlib.Path(__file__).name}"
                )
            else:
                note(f"{name}: {image} runs as {image_user}")

        # Written even when this run found problems: each entry is a proof that
        # was established, and a defect elsewhere does not make it untrue. The
        # image that failed simply has no proof, so the next run pulls it again.
        save_proofs(proof_cache, proven)
        elapsed = time.monotonic() - started

    for problem in problems:
        print(f"  {problem}", file=sys.stderr)

    if problems:
        print(
            f"\n{len(problems)} problem(s) in {path.name}",
            file=sys.stderr,
        )
        return 1

    healthy_deps = sum(
        1
        for svc in services.values()
        for cfg in ((svc or {}).get("depends_on") or {}).values()
        if (cfg.get("condition") if isinstance(cfg, dict) else cfg) == "service_healthy"
    )
    checks = sum(1 for svc in services.values() if (svc or {}).get("healthcheck"))
    summary = (
        f"{path.name} OK — {checks} healthcheck(s), "
        f"{healthy_deps} service_healthy dependency/dependencies, all satisfiable"
    )
    summary += f"; {RELOAD_SCRIPT.name} probes agree with them"
    if probe:
        # The count is the point. A probe loop that silently stopped matching
        # anything would otherwise print this same green line having done
        # nothing at all.
        summary += f"; {probed} binary/binaries exec'd inside {len(needed)} pinned image(s) in {elapsed:.0f}s"
        # Said separately and never folded into the count above, because the two
        # are different claims: one is work this run did, the other is work an
        # earlier run did against bytes that cannot have changed since. A single
        # number covering both would be the "(24 fixtures)" problem (#614).
        if carried:
            summary += (
                f"; {len(images) - len(needed)} image(s) carried a proof from an "
                f"earlier run at the same digest and were not pulled"
            )
    else:
        summary += " (images NOT probed — pass --probe to exec each healthcheck binary inside its image)"
    print(summary)
    return 0


if __name__ == "__main__":
    sys.exit(main())
