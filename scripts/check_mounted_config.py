#!/usr/bin/env python3
"""Check that each container is running the config the repository says it is.

THE FAILURE THIS EXISTS FOR (#355). On 2026-09-06, `make converge` reported
success, `make up` reported success, `reload-config.sh` reported `reloaded
prometheus`, and `check_container_health.py` reported prometheus healthy.
Prometheus was running the previous config: the `blackbox-latency` job added by
#166 did not exist inside the container, and its three targets never appeared.

    grep -c blackbox-latency  .../prometheus.yaml            2
    docker exec prometheus grep -c ... /etc/prometheus/...   0

compose.yaml bind-mounted four config files INDIVIDUALLY (in 2026-12 it
bind-mounts twenty single files, six of them committed config), and a
single-file bind mount is pinned to the inode. `git merge` and `git checkout` write a temporary
file and rename it over the target, so the file gets a new inode and the
container keeps pointing at the old one. `/-/reload` then returns 200 having
faithfully re-read the pre-merge content.

`scripts/reload-config.sh` already knows this shape — it records that
render-config.sh truncates with `>` to keep the inode, and that
write-temp-then-mv "would leave the mount pointing at the old inode". That
covers the files this repository WRITES. It never covered the files git
REWRITES, which is every committed config.

WHY IT IS NOT RARE. `docker compose up -d` recreates a container only when its
service definition changes, so a config-only commit recreates nothing and the
stale mount survives the deploy. That is the normal case for most changes here.
It went unnoticed until #166 only because the deploys before it happened to
change compose.yaml as well (#187, #330, #186), which recreated everything.

WHY NOTHING ELSE CATCHES IT. Each existing check answers its own question
correctly: reload-config.sh asserts the reload was ACCEPTED, and it was;
check_container_health.py asserts the container is HEALTHY, and it was, serving
the old config perfectly; `make validate` asserts the REPOSITORY is coherent,
and it is. None of them asks whether what is running is what the repository
says.

CONTENT, NOT INODE. Comparing inodes would detect this particular mechanism and
is what #355 first proposed. Comparing the bytes is strictly better: it is the
question actually worth asking, it catches divergence from any cause, and it
works on containers with no shell.

READ THROUGH THE CONTAINER'S MOUNT NAMESPACE, NOT `docker cp`. This used
`docker cp`, and that made the check unable to fail. For a path that is a bind
mount, the daemon resolves it to the mount's SOURCE on the host and opens it
afresh, so it reads the file git just wrote, not the inode the container is
pinned to. The check then compared the new file with itself. Measured on
2026-10-01 with a file replaced by rename under a running container: `docker
exec cat` said `old`, `docker cp` said `new`. It was found on 2026-09-30, when
this reported blackbox.yaml as matching while the blackbox exporter ran without
the module #182 had just added.

What reads the pinned inode is the container's own view: /proc/1/root/<path>,
opened from a helper that shares its PID namespace. It is not `docker exec cat`,
because `loki` is distroless and holds only /usr/bin/loki. The helper needs
CAP_SYS_PTRACE: the kernel allows /proc/<pid>/root only to the same uid or to
that capability, and the services run as their own uids. That is one capability
on a throwaway container with no network, which reads a file and exits, plus
DAC_READ_SEARCH, because root with every capability dropped cannot read a 0640
file it does not own, and Grafana's TLS key is one (`docker cp` read as the
daemon, so it never met this). DAC_READ_SEARCH lets it read, never write. The
helper is the pinned Alloy image, found through scripts/image-for.sh, because it
has `cat` and is already on every host that runs a stack.

WHAT IT DOES NOT COVER, deliberately: files this repository renders rather than
commits. alertmanager/.rendered is a DIRECTORY mount, so a replaced file inside
it is visible to the container immediately, and its contents are secrets that
must not be read back out and compared here. check_alert_channels.py --live
covers that side from inside the container instead.

Usage: scripts/check_mounted_config.py [--fix] [STACK]
       --fix force-recreates the services whose config has gone stale.
       scripts/check_mounted_config.py --self-test
       --self-test proves the reader sees a stale mount as stale, on a
       throwaway container: the case `docker cp` passed for its first
       three weeks.
"""

from __future__ import annotations

import argparse
import functools
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Callable

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()

REPO = pathlib.Path(__file__).resolve().parent.parent

GREEN = "\033[0;32m"
RED = "\033[0;31m"
YELLOW = "\033[0;33m"
BLUE = "\033[0;34m"
RESET = "\033[0m"


def bind_source_target(volume: object) -> tuple[str, str] | None:
    """(host source, container target) of a host bind mount, in either compose form.

    The short form is `./src:/dst[:ro]`. The long form is a mapping with
    `type: bind`, `source` and `target`, which a stack uses when it needs
    `bind: {create_host_path: false}` (stacks/sensitive, and the observability
    alloy's syslog TLS files, #1049). Only the short form was read until
    then, so a long-form mount was never compared at all. Named volumes,
    tmpfs and anything not on a host path return None.
    """
    if isinstance(volume, str):
        if not volume.startswith((".", "/")):
            return None
        parts = volume.split(":")
        return (parts[0], parts[1]) if len(parts) >= 2 else None
    if isinstance(volume, dict) and volume.get("type") == "bind":
        source, target = volume.get("source"), volume.get("target")
        if isinstance(source, str) and isinstance(target, str) and source.startswith((".", "/")):
            return source, target
    return None


def single_file_mounts(stack: str) -> list[tuple[str, str, pathlib.Path | None, str]]:
    """(service, container name, host path, container path) per single-FILE bind mount.

    Directory mounts are excluded and do not need to be here: a file replaced
    inside a mounted directory is visible to the container at once, which is why
    prometheus/targets/ picked up blackbox-latency.yaml through the same merge
    that stranded prometheus.yaml.
    """
    stack_dir = REPO / "stacks" / stack
    compose = yaml.safe_load((stack_dir / "compose.yaml").read_text(encoding="utf-8"))
    found: list[tuple[str, pathlib.Path, str]] = []
    for service, spec in (compose.get("services") or {}).items():
        if spec.get("profiles"):
            continue
        for volume in spec.get("volumes", []) or []:
            bound = bind_source_target(volume)
            if bound is None:
                continue
            source, target = bound
            host = (stack_dir / source).resolve()
            container = spec.get("container_name") or service
            if host.is_file():
                found.append((service, container, host, target))
            elif not host.exists() and not host.is_dir():
                # A declared mount whose source does not exist is not dropped.
                # Docker CREATES a directory at a missing bind-mount source, so
                # the container silently gets a directory where its config
                # should be — which is the #69 failure, and reporting nothing
                # here would be the same silence in a new place. Returned with
                # host=None so the caller can name it, and fail it when the
                # container is running.
                found.append((service, container, None, target))
    return found


@functools.cache
def helper_image() -> str:
    """The pinned image the reader runs, from compose.yaml via image-for.sh.

    Never a literal: check_compose_health.py's rule holds here too, and nothing
    in this file names an image itself.
    """
    result = subprocess.run(
        [str(REPO / "scripts" / "image-for.sh"), "alloy"],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0 or not result.stdout.strip():
        sys.exit(f"could not resolve the helper image: {result.stderr.strip()}")
    return result.stdout.strip()


def container_copy(container: str, target: str) -> bytes | None:
    """What the container's processes see at that path, or None if unreadable.

    Through /proc/1/root in the container's PID namespace, which resolves the
    path in ITS mount namespace and so reads the inode the bind mount is pinned
    to. `docker cp` does not: see READ THROUGH THE CONTAINER'S MOUNT NAMESPACE
    in the module docstring.

    A target that is a symlink in the image is followed by hand, inside
    /proc/1/root. The kernel resolves an ABSOLUTE link met under /proc/1/root
    against the reader's root, not the container's, so `cat` alone read the
    helper's own file. The case is /etc/localtime: most images have it as a
    link to /usr/share/zoneinfo/Etc/UTC, and a bind mount over it lands on the
    link's target. While the hosts were on UTC the helper's copy happened to
    match. When trinity moved to America/Los_Angeles (ADR-0167), immich-server
    was reported stale after every recreate, and that froze the sensitive
    stack on 2026-12-02. Only the last component is followed, which covers
    every mount here; a link in a parent directory would still resolve on the
    helper's side.
    """
    follow = (
        'p=$1; n=0; while [ "$n" -lt 8 ] && l=$(readlink "/proc/1/root$p"); do '
        "case $l in /*) p=$l ;; *) p=${p%/*}/$l ;; esac; n=$((n+1)); done; "
        'exec cat "/proc/1/root$p"'
    )
    result = subprocess.run(
        [
            "docker",
            "run",
            "--rm",
            "--pid",
            f"container:{container}",
            "--cap-drop",
            "ALL",
            "--cap-add",
            "SYS_PTRACE",
            "--cap-add",
            "DAC_READ_SEARCH",
            "--network",
            "none",
            "--label",
            "homelab.logs=off",
            "--entrypoint",
            "sh",
            helper_image(),
            "-c",
            follow,
            "follow",
            target,
        ],
        capture_output=True,
        check=False,
    )
    if result.returncode != 0:
        return None
    return result.stdout


def host_copy(host: pathlib.Path) -> bytes | None:
    """The file's bytes on the host, or None if this user may not read it.

    The Wazuh cert generator chowns each leaf to the uid of the container that
    reads it (999 for the manager's, 1000 for the others) at mode 0400, so the
    deploy user cannot read some of them from the host. They are generated once
    and never edited, so the edit-then-reload drift this guard catches cannot
    reach them; the callers skip them rather than crash.
    """
    try:
        return host.read_bytes()
    except PermissionError:
        return None


def still_stale(
    mounts: list[tuple[str, str, pathlib.Path | None, str]],
    recreated: set[str],
    read: Callable[[str, str], bytes | None] = container_copy,
) -> list[str]:
    """The recreated services whose container still differs from the host.

    A file the first pass skipped as unreadable is skipped here too. This pass
    once read it unguarded, so on 2026-12-22 a rules-only change to the Wazuh
    manager recreated it correctly and then crashed on its certificate, which
    stopped `make up` before the health check and the applied record.
    """
    still: set[str] = set()
    for service, container, host, target in mounts:
        if host is None or service not in recreated:
            continue
        expected = host_copy(host)
        if expected is not None and read(container, target) != expected:
            still.add(service)
    return sorted(still)


def summary(stack: str, checked: int, total: int, skipped: int) -> str:
    """The closing line of a run with nothing stale. Skips are named, not
    hidden: a run that compared nothing is how the lab's name bug passed as OK."""
    note = f"; {skipped} skipped, see SKIP above" if skipped else ""
    if checked == 0:
        return f"mounted config NOT COMPARED — 0 of {total} single-file mount(s) in {stack!r} were read{note}"
    return f"mounted config OK — {checked} single-file mount(s) in {stack!r} match the repository{note}"


def missing_line(stack: str, services: list[str]) -> str:
    """The error for running containers whose single-file mount source is gone.

    Not a skip: Docker creates an empty directory at a missing bind-mount
    source, so the container runs with a directory where its config should be
    (#69), and a recreate would only do that again. Nothing is recreated for
    it; the file has to come back first."""
    names = ", ".join(sorted(set(services)))
    return (
        f"{len(set(services))} running container(s) in {stack!r} with a single-file mount whose source "
        f"is missing from this checkout: {names}. Restore the file (certificates/ is gitignored, so run "
        f"this from the deployment checkout, not a worktree) and run it again."
    )


def self_test() -> int:
    """The failure this file exists for, reproduced, against container_copy.

    A throwaway container gets a single-file bind mount. The file is then
    replaced the way git replaces it: written to a temporary name and renamed
    over the original. The container's processes still see the old bytes, so
    container_copy must return them, and a check comparing that with the host
    must fail. Then the file is rewritten IN PLACE, keeping its inode, which a
    container does see, so container_copy must return the new bytes.

    The first case is the one `docker cp` passed: it returned the new bytes,
    so a check built on it could never fail. The container runs as a non-root
    uid with every capability dropped, as loki does, so the reader's
    capabilities are tested against the hardest target the stacks have.
    """
    failures = 0

    def check(name: str, ok: bool) -> None:
        nonlocal failures
        print(f"{GREEN if ok else RED}  {'PASS' if ok else 'FAIL'}{RESET} {name}")
        failures += not ok

    # Which mounts are read at all. Pure, so these run without a daemon.
    check("a short-form bind is read", bind_source_target("./a.yaml:/etc/a.yaml:ro") == ("./a.yaml", "/etc/a.yaml"))
    check(
        "a long-form bind is read (#1049's syslog TLS files)",
        bind_source_target(
            {
                "type": "bind",
                "source": "../../certificates/syslog.pem",
                "target": "/etc/syslog-tls/cert.pem",
                "read_only": True,
                "bind": {"create_host_path": False},
            }
        )
        == ("../../certificates/syslog.pem", "/etc/syslog-tls/cert.pem"),
    )
    check("a named volume is not", bind_source_target("alloy-data:/var/lib/alloy/data") is None)
    check(
        "a long-form named volume is not",
        bind_source_target({"type": "volume", "source": "alloy-data", "target": "/data"}) is None,
    )
    check("tmpfs is not", bind_source_target({"type": "tmpfs", "target": "/tmp"}) is None)
    check("a short form with no target is not", bind_source_target("./only") is None)

    # The closing line. Pure, so these run without a daemon too.
    check("a run that compared nothing says so", summary("lab", 0, 3, 3).startswith("mounted config NOT COMPARED"))
    check("and counts the skips", "3 skipped" in summary("lab", 0, 3, 3))
    check("a run that compared some is OK", summary("lab", 2, 3, 1).startswith("mounted config OK — 2"))
    check("a clean run names no skips", "skipped" not in summary("lab", 3, 3, 0))
    check(
        "a missing mount source is named as an error, each service once",
        missing_line("lab", ["grafana", "grafana", "loki"]).startswith("2 running container(s) in 'lab'")
        and "grafana, loki" in missing_line("lab", ["loki", "grafana"]),
    )

    # The re-check after a recreate. The container's side is a stub, so these
    # run without a daemon. The unreadable file raises by itself rather than by
    # its mode, because root (CI, some hosts) reads a 0400 file anyway.
    class Unreadable(type(pathlib.Path())):
        def read_bytes(self) -> bytes:
            raise PermissionError(13, "Permission denied", str(self))

    with tempfile.TemporaryDirectory(prefix="mounted-config-selftest.") as tmp:
        rules = pathlib.Path(tmp) / "local_rules.xml"
        rules.write_bytes(b"new\n")
        cert = Unreadable(tmp, "manager-key.pem")
        manager = [("manager", "soc-manager", cert, "/key.pem"), ("manager", "soc-manager", rules, "/rules.xml")]
        check("a host file this user cannot read is None, not a crash", host_copy(cert) is None)
        check("a readable one is its bytes", host_copy(rules) == b"new\n")
        check(
            "after a recreate, an unreadable file is skipped and the rest compared (soc, 2026-12-22)",
            still_stale(manager, {"manager"}, lambda _c, _t: b"new\n") == [],
        )
        check(
            "and a file that is still old is still reported beside it",
            still_stale(manager, {"manager"}, lambda _c, _t: b"old\n") == ["manager"],
        )
        check(
            "a file the container cannot show counts as stale",
            still_stale(manager, {"manager"}, lambda _c, _t: None) == ["manager"],
        )
        check(
            "a service that was not recreated is not re-checked, nor a missing source",
            still_stale([*manager, ("alloy", "soc-alloy", None, "/a")], {"alloy"}, lambda _c, _t: b"old\n") == [],
        )

    # shutil.which first: with no docker binary at all, subprocess.run raises
    # FileNotFoundError rather than returning non-zero, and the self-test
    # crashed where it should have skipped (self-tests.sh on a host with no
    # Docker reported it as a failure).
    if (
        shutil.which("docker") is None
        or subprocess.run(["docker", "info"], capture_output=True, check=False).returncode != 0
    ):
        print(f"{YELLOW}  SKIP{RESET} the container half of --self-test needs a docker daemon")
        return 1 if failures else 0

    work = pathlib.Path(tempfile.mkdtemp(prefix="mounted-config-selftest."))
    container = f"mounted-config-selftest-{os.getpid()}"
    config = work / "config.yml"
    config.write_bytes(b"old\n")
    try:
        started = subprocess.run(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--name",
                container,
                "--user",
                "10001:10001",
                "--cap-drop",
                "ALL",
                "--read-only",
                "--security-opt",
                "no-new-privileges:true",
                "--network",
                "none",
                "--label",
                "homelab.logs=off",
                "-v",
                f"{config}:/etc/selftest/config.yml:ro",
                "--entrypoint",
                "sleep",
                helper_image(),
                "300",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if started.returncode != 0:
            print(f"{RED}  FAIL{RESET} could not start the fixture container: {started.stderr.strip()}")
            return 1

        check(
            "reads the mounted file before any change",
            container_copy(container, "/etc/selftest/config.yml") == b"old\n",
        )

        replacement = work / "config.yml.tmp"
        replacement.write_bytes(b"new\n")
        replacement.replace(config)  # rename over the target, as git does
        inside = container_copy(container, "/etc/selftest/config.yml")
        check("after a rename, reads the old inode the container is pinned to", inside == b"old\n")
        check(
            "after a rename, so the comparison with the host FAILS",
            inside is not None and inside != config.read_bytes(),
        )

        with config.open("r+b") as f:  # same inode, as render-config.sh writes
            f.truncate(0)
            f.write(b"in place\n")
        # The container's inode is still the pre-rename one, so an in-place
        # write to the NEW file must not show through. That is the point.
        check(
            "an in-place write to the new file does not reach the old inode",
            container_copy(container, "/etc/selftest/config.yml") == b"old\n",
        )
    finally:
        subprocess.run(["docker", "rm", "-f", container], capture_output=True, check=False)
        shutil.rmtree(work, ignore_errors=True)

    # And the in-place case the right way round: a fresh container on a file
    # that is then rewritten in place sees the change, so a stack whose files
    # are written that way is not reported stale for nothing.
    work = pathlib.Path(tempfile.mkdtemp(prefix="mounted-config-selftest."))
    config = work / "config.yml"
    config.write_bytes(b"before\n")
    try:
        subprocess.run(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--name",
                container,
                "--user",
                "10001:10001",
                "--cap-drop",
                "ALL",
                "--read-only",
                "--network",
                "none",
                "--label",
                "homelab.logs=off",
                "-v",
                f"{config}:/etc/selftest/config.yml:ro",
                "--entrypoint",
                "sleep",
                helper_image(),
                "300",
            ],
            capture_output=True,
            check=True,
        )
        with config.open("r+b") as f:
            f.truncate(0)
            f.write(b"after\n")
        inside = container_copy(container, "/etc/selftest/config.yml")
        check(
            "an in-place write to the mounted inode is seen, and matches", inside == b"after\n" == config.read_bytes()
        )
    finally:
        subprocess.run(["docker", "rm", "-f", container], capture_output=True, check=False)
        shutil.rmtree(work, ignore_errors=True)

    # A mount over a path that is a symlink in the image, as immich-server's
    # /etc/localtime is. The helper image has the same link, to Etc/UTC, so a
    # reader that let the kernel follow it would read the helper's own UTC
    # file and call a correct mount stale (trinity, 2026-12-02).
    work = pathlib.Path(tempfile.mkdtemp(prefix="mounted-config-selftest."))
    zone = work / "Los_Angeles"
    zone.write_bytes(b"a zone that is not UTC\n")
    try:
        subprocess.run(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--name",
                container,
                "--user",
                "10001:10001",
                "--cap-drop",
                "ALL",
                "--read-only",
                "--network",
                "none",
                "--label",
                "homelab.logs=off",
                "-v",
                f"{zone}:/etc/localtime:ro",
                "--entrypoint",
                "sleep",
                helper_image(),
                "300",
            ],
            capture_output=True,
            check=True,
        )
        check(
            "a mount over a symlinked path reads what the container sees, not the helper's file",
            container_copy(container, "/etc/localtime") == zone.read_bytes(),
        )
    finally:
        subprocess.run(["docker", "rm", "-f", container], capture_output=True, check=False)
        shutil.rmtree(work, ignore_errors=True)

    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("stack", nargs="?", default="observability")
    ap.add_argument(
        "--fix",
        action="store_true",
        help="force-recreate the services whose mounted config has gone stale",
    )
    ap.add_argument("--self-test", action="store_true", help="prove the reader sees a stale mount as stale")
    args = ap.parse_args()
    if args.self_test:
        return self_test()

    mounts = single_file_mounts(args.stack)
    if not mounts:
        print(f"{args.stack}: no single-file bind mounts — nothing can go stale this way")
        return 0

    running = subprocess.run(
        ["docker", "ps", "--format", "{{.Names}}"],
        capture_output=True,
        text=True,
        check=False,
    )
    if running.returncode != 0:
        sys.exit("docker is not available — this is a deploy-time check")
    alive = set(running.stdout.split())

    stale: list[str] = []
    missing: list[str] = []
    checked = 0
    skipped = 0
    # `docker ps` prints container names, and a stack that sets `container_name`
    # (stacks/lab prefixes every service with `lab-`) names its containers
    # differently from its services. Matching the service name against that
    # list skipped every lab container as "not running" from the day the
    # stack landed, and reported "0 mount(s) match" as OK — the #355 guard
    # was never guarding the lab. The service name is still what compose
    # wants for --force-recreate below.
    for service, container, host, target in mounts:
        if container not in alive:
            print(f"{YELLOW}  SKIP{RESET} {service} is not running")
            skipped += 1
            continue
        if host is None:
            # The container is running, so this is the checkout it runs from
            # or should be: a mount source gone missing, which Docker papers
            # over with an empty directory. Certificates are gitignored, so a
            # worktree has none; there it says to run this where the stack
            # runs. Either way it is not a pass, and the run fails for it.
            print(
                f"{RED}  FAIL{RESET} {service}: no host file for {target} — "
                f"missing from this checkout (gitignored, or deleted)"
            )
            missing.append(service)
            continue
        host_bytes = host_copy(host)
        if host_bytes is None:
            print(
                f"{YELLOW}  SKIP{RESET} {service}: {host.name} is not readable here "
                f"(generated cert, owned by the container's uid)"
            )
            skipped += 1
            continue
        inside = container_copy(container, target)
        if inside is None:
            print(f"{RED}  FAIL{RESET} {service}: cannot read {target} from the container")
            stale.append(service)
            continue
        checked += 1
        if inside == host_bytes:
            print(f"{GREEN}  PASS{RESET} {service}: {host.name} matches what is mounted")
        else:
            print(f"{RED}  FAIL{RESET} {service}: {host.name} on disk differs from what the container has at {target}")
            stale.append(service)

    if missing:
        print("\n" + missing_line(args.stack, missing), file=sys.stderr)
    if not stale:
        if missing:
            return 1
        print("\n" + summary(args.stack, checked, len(mounts), skipped))
        return 0

    if not args.fix:
        sys.stdout.flush()
        print(
            f"\n{len(stale)} container(s) running a config the repository does not "
            f"have: {', '.join(sorted(set(stale)))}\n"
            f"A single-file bind mount is pinned to the inode, and git replaces it. "
            f"The reload returned 200 on the old bytes. Fix with:\n"
            f"  docker compose -f stacks/{args.stack}/compose.yaml up -d "
            f"--force-recreate {' '.join(sorted(set(stale)))}",
            file=sys.stderr,
        )
        return 1

    # --fix, which is what `make up` uses. Recreating is the only thing that
    # rebinds the mount — a reload cannot, because the reload is not what is
    # broken.
    print(f"\n{BLUE}--{RESET} recreating: {', '.join(sorted(set(stale)))}")
    result = subprocess.run(
        [
            "docker",
            "compose",
            "-f",
            str(REPO / "stacks" / args.stack / "compose.yaml"),
            "up",
            "-d",
            "--force-recreate",
            *sorted(set(stale)),
        ],
        capture_output=False,
        check=False,
    )
    if result.returncode != 0:
        print("\nrecreate failed", file=sys.stderr)
        return 1

    # And then assert it worked, rather than assuming. A recreate that silently
    # rebound nothing would otherwise leave this reporting success for the exact
    # failure it exists to catch.
    still = still_stale(mounts, set(stale))
    if still:
        print(f"\nstill stale after recreate: {', '.join(still)}", file=sys.stderr)
        return 1
    print(f"{GREEN}  PASS{RESET} recreated, and the config now matches")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
