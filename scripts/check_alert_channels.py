#!/usr/bin/env python3
"""Check that Alertmanager can actually read the URLs it notifies through.

THE FAILURE THIS EXISTS FOR (#214). Between 03:06 and 13:32 on 2026-08-31,
Alertmanager failed 471 of 493 notification attempts — every receiver, for ten
and a half hours:

    notify retry canceled due to unrecoverable error after 1 attempts:
    read url_file: open /etc/alertmanager/secrets/urgent_url:
    no such file or directory

All four destinations read their URL from `/etc/alertmanager/secrets/`, so all
four went down together. `AlertmanagerNotificationsFailing` fired correctly at
03:16 and stayed firing until 13:46 — and could not be delivered, because the
thing it was reporting was the delivery path. `IloBatteryCondition` was firing
and undeliverable through the whole window.

Nothing else can see this. `alertmanager_config_last_reload_successful` stays 1,
because the config parses fine; it is the `url_file` TARGET that is absent, and
a missing one is not a config error. Alertmanager opens it at notify time, so
the stack starts, `amtool check-config` passes, and the first real alert is what
discovers the file is gone.

Three checks, because the question has three different homes:

  static   Every `url_file` in alertmanager.yaml is rendered by render-config.sh
           and vice versa. Pure text, no secrets, so CI runs it — which is where
           "added a receiver, forgot AM_CHANNELS" should be caught, rather than
           on the monitoring host at deploy time.

  --files  Each rendered file exists and is NON-EMPTY on this host. The existing
           assertion in render-config.sh checks existence only, and an empty file
           passes it: a SOPS key that is present but blank renders zero bytes,
           and Alertmanager POSTs to the empty string. Deploy host only.

  --live   Each file exists and is non-empty AS THE CONTAINER SEES IT. This is
           the one that would have caught #214, because there the files were
           present on the host and absent inside the container — a stale bind
           mount, a partial render into a directory the container already had
           open, or a replaced inode. Asking the host proves nothing about what
           Alertmanager can open.

WHAT THIS DELIBERATELY DOES NOT DO. It does not ask Alertmanager whether it is
healthy, and it does not send a test notification. #214 is a recursive failure —
the alert about the broken delivery path travelled the broken delivery path —
and a check that depends on the same path inherits the same blind spot. Every
assertion here reads a file, and none of them needs a notification to succeed.

The dead man's switch is the other half of the answer and is not this: it is what
notices when the whole path is down. It was tripped on purpose on 2026-09-09 and
did (#288); the times are in docs/runbooks/verify-the-alert-path.md.

Usage: scripts/check_alert_channels.py [--files] [--live] [STACK]
"""

from __future__ import annotations

import argparse
import pathlib
import re
import subprocess
import sys
import urllib.parse

REPO = pathlib.Path(__file__).resolve().parent.parent

GREEN = "\033[0;32m"
RED = "\033[0;31m"
YELLOW = "\033[0;33m"
RESET = "\033[0m"

# Anchored on `url_file:` rather than on the path fragment, for the reason
# render-config.sh records: a bare `secrets/[a-z_]+` also matches
# `secrets/observability.sops.yaml` in a comment, and reports prose as a channel.
# `credentials_file` too since #136: the in-house ntfy's bearer token is read
# from the same directory and missing it fails the same way — at notify time.
URL_FILE = re.compile(r"(?:url|credentials)_file:\s*(/etc/alertmanager/secrets/([a-z_]+))")

# The pairs render-config.sh writes, read out of that script rather than
# duplicated here. Two copies of this list is exactly the drift the check is for.
AM_CHANNEL = re.compile(r'^\s*"([A-Z_]+):([a-z_]+)"\s*$', re.MULTILINE)


def failures() -> list[str]:
    return _FAILURES


_FAILURES: list[str] = []
_WARNINGS: list[str] = []

# WHAT THE HEARTBEAT URL HAS TO BE, which is a different question from whether
# it is readable (#359).
#
# The heartbeat receiver exists to answer #214's recursive failure: an alert
# about the broken delivery path travelled the broken delivery path. It works by
# ABSENCE — something off this host expects a ping every 5 minutes and shouts
# when one does not arrive. `docs/runbooks/verify-the-alert-path.md` names the
# services that can do that.
#
# On 2026-09-06 all four receivers, the heartbeat included, pointed at ntfy.sh.
# ntfy is a push service: it delivers what it is sent and has no notion of an
# expected interval, so it cannot notice a message that never came. Every
# assertion above passed — the file was present, non-empty and readable by the
# container — because those are properties of the CONFIGURATION and this is a
# property of the DESTINATION. That is why it took a person reading a runbook to
# find, and why it is worth encoding here.
#
# Matched on host, and on the URL path only for Uptime Kuma, which is
# self-hosted and can live on any hostname. NEITHER IS EVER PRINTED beyond the
# host: docs/security.md's rule about what is published applies to a URL that
# carries a topic or a check id in it.
WATCHERS = {
    "hc-ping.com",  # Healthchecks.io
    "healthchecks.io",
    "cronitor.link",
    "cronitor.io",
    "nosnch.in",  # Dead Man's Snitch
    "uptime.betterstack.com",
    "betteruptime.com",
}
PUSH_ONLY = {
    "ntfy.sh",
    "api.pushover.net",
    "hooks.slack.com",
    "discord.com",
    "discordapp.com",
    "api.telegram.org",
}
UPTIME_KUMA_PATH = "/api/push/"
# Anything in the house's own domain — since #136 that includes the ntfy the
# real alerts go to. Worse than a push service, not the same: a watcher inside
# the house fails with the house, so the heartbeat would stop being delivered
# at the moment it had something to say. That one IS fixable from here, so it
# is a failure rather than a warning.
IN_HOUSE_SUFFIX = ".matrix.elysium"


def warn(msg: str) -> None:
    print(f"{YELLOW}  WARN{RESET} {msg}")
    _WARNINGS.append(msg)


def ok(msg: str) -> None:
    print(f"{GREEN}  PASS{RESET} {msg}")


def bad(msg: str) -> None:
    print(f"{RED}  FAIL{RESET} {msg}")
    _FAILURES.append(msg)


def skip(msg: str) -> None:
    print(f"{YELLOW}  SKIP{RESET} {msg}")


def declared(stack: str) -> tuple[set[str], set[str]]:
    """(url_files named in alertmanager.yaml, files render-config.sh writes)."""
    config = REPO / "stacks" / stack / "alertmanager" / "alertmanager.yaml"
    if not config.is_file():
        sys.exit(f"no alertmanager.yaml for stack {stack!r} at {config}")
    wanted = {m.group(2) for m in URL_FILE.finditer(config.read_text(encoding="utf-8"))}

    render = (REPO / "scripts" / "render-config.sh").read_text(encoding="utf-8")
    block = render[render.index("AM_CHANNELS=(") :]
    block = block[: block.index(")")]
    rendered = {m.group(2) for m in AM_CHANNEL.finditer(block)}
    return wanted, rendered


def check_heartbeat_destination(container: str, name: str) -> None:
    """Whether the heartbeat points at something that watches for ABSENCE.

    Reads the URL from inside the container and reports only its host. The path
    carries a topic or a check id and is never printed — the classification
    needs it for Uptime Kuma, which is self-hosted and identified by path
    rather than by hostname, so it is inspected and discarded.
    """
    result = subprocess.run(
        ["docker", "exec", container, "cat", f"/etc/alertmanager/secrets/{name}"],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        warn(f"could not read {name} to classify its destination")
        return

    url = result.stdout.strip()
    parsed = urllib.parse.urlparse(url)
    host = (parsed.hostname or "").lower()
    if not host:
        bad(f"{name} is not a URL this can parse — the heartbeat may not deliver at all")
        return

    if host == IN_HOUSE_SUFFIX[1:] or host.endswith(IN_HOUSE_SUFFIX):
        bad(
            f"{name} points at {host}, which is INSIDE the house. The dead man's "
            f"switch has to live off this estate or it dies with it — point it "
            f"back at the external watcher (docs/runbooks/verify-the-alert-path.md, "
            f"#408)"
        )
        return

    if host in WATCHERS or UPTIME_KUMA_PATH in parsed.path:
        ok(f"{name} points at {host}, which watches for absence")
        return

    if host in PUSH_ONLY:
        warn(
            f"{name} points at {host}, which is a PUSH service and cannot detect "
            f"absence.\n       The heartbeat is delivered and nothing is waiting "
            f"for it, so if Prometheus stops\n       evaluating, Alertmanager "
            f"dies, or this host loses outbound network, nothing\n       "
            f"external notices — the exact failure the heartbeat exists to "
            f"answer (#214).\n       Fix: a check on a service that expects a "
            f"ping every 5m with a 15m grace, notifying\n       somewhere that "
            f"is NOT this stack. See docs/runbooks/verify-the-alert-path.md. "
            f"(#359)"
        )
        return

    warn(
        f"{name} points at {host}, which this check does not recognise as either "
        f"a watcher or a push service. If it expects a ping on an interval, add "
        f"it to WATCHERS; if it cannot detect absence, it is not a dead man's "
        f"switch (#359)"
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("stack", nargs="?", default="observability")
    ap.add_argument(
        "--files",
        action="store_true",
        help="also assert the rendered files exist and are non-empty on this host",
    )
    ap.add_argument(
        "--live",
        action="store_true",
        help="also assert the running container can see them (needs docker)",
    )
    args = ap.parse_args()

    # Only the estate's stack runs an Alertmanager (ADR-0020 gives the lab none,
    # and soc, media and sensitive follow it). `make up` runs this for every
    # stack, and until 2026-09-20 a stack without one failed here on its last
    # step — after compose, the reload and the health check had all succeeded —
    # so `make up STACK=lab` exited 1 over a file it was right not to have.
    # A stack with no Alertmanager service has no notification path to check.
    compose = REPO / "stacks" / args.stack / "compose.yaml"
    if not compose.is_file():
        sys.exit(f"no compose.yaml for stack {args.stack!r} at {compose}")
    if not re.search(r"^  alertmanager:\s*$", compose.read_text(encoding="utf-8"), re.MULTILINE):
        print(f"  NOTE stack {args.stack!r} declares no alertmanager service — no notification path to check")
        return 0

    wanted, rendered = declared(args.stack)
    if not wanted:
        sys.exit(
            "alertmanager.yaml names no url_file at all — either every receiver "
            "was rewritten to an inline url, or this parser has stopped matching. "
            "Both are worth stopping for."
        )

    # 1. Both directions. A url_file nothing renders is #214's failure waiting to
    #    happen; a rendered file nothing reads is a secret written for no reason.
    for name in sorted(wanted - rendered):
        bad(f"alertmanager.yaml reads {name}, which AM_CHANNELS does not render")
    for name in sorted(rendered - wanted):
        bad(f"AM_CHANNELS renders {name}, which no receiver reads")
    if wanted == rendered:
        ok(f"{len(wanted)} secret file(s) declared and rendered: {', '.join(sorted(wanted))}")

    out_dir = REPO / "stacks" / args.stack / "alertmanager" / ".rendered"

    # 2. On disk. Existence AND size: render-config.sh already asserts the first,
    #    and an empty file passes it while producing a POST to the empty string.
    checked_files = False
    if args.files:
        if not out_dir.is_dir():
            skip(f"{out_dir.relative_to(REPO)} does not exist — nothing rendered here")
        else:
            checked_files = True
            for name in sorted(wanted):
                path = out_dir / name
                if not path.is_file():
                    bad(f"{name} is not rendered on this host")
                elif path.stat().st_size == 0:
                    bad(f"{name} is rendered but EMPTY — Alertmanager would POST to nothing")
                else:
                    ok(f"{name} rendered, {path.stat().st_size} bytes")

    # 3. As the container sees it. The only one of the three that would have
    #    caught #214, where the files were on the host and not in the container.
    checked_live = False
    if args.live:
        container = "alertmanager"
        probe = subprocess.run(
            ["docker", "inspect", "-f", "{{.State.Status}}", container],
            capture_output=True,
            text=True,
            check=False,
        )
        if probe.returncode != 0:
            skip(f"no {container} container here — the container's view is unchecked")
        elif probe.stdout.strip() != "running":
            bad(f"{container} is {probe.stdout.strip()}, so nothing can notify")
        else:
            checked_live = True
            for name in sorted(wanted):
                # `wc -c` rather than `test -s`, so an empty file and a missing
                # one are different messages. Alertmanager treats them the same
                # way — badly — but the operator does not.
                result = subprocess.run(
                    ["docker", "exec", container, "wc", "-c", f"/etc/alertmanager/secrets/{name}"],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                if result.returncode != 0:
                    detail = (result.stderr or result.stdout).strip().splitlines()
                    bad(f"{container} cannot read {name} — {detail[-1] if detail else 'unknown error'}")
                    continue
                size = int(result.stdout.split()[0])
                if size == 0:
                    bad(f"{container} sees {name} as empty — it would POST to nothing")
                else:
                    ok(f"{container} can read {name}, {size} bytes")
                    if name == "heartbeat_url":
                        check_heartbeat_destination(container, name)

    if _FAILURES:
        sys.stdout.flush()
        print(
            f"\n{len(_FAILURES)} problem(s) with the notification path. Every "
            f"receiver reads from the same directory, so these fail together — "
            f"which is how #214 lasted ten and a half hours.",
            file=sys.stderr,
        )
        return 1

    # What was actually checked, not what was asked for. A summary that counted
    # a skipped check would be the same green line either way, which is the
    # thing this repository keeps writing checks to avoid.
    checked = ["config"] + (["files"] if checked_files else []) + (["container"] if checked_live else [])
    print(f"\nalert channels OK — {len(wanted)} secret file(s), checked against: {', '.join(checked)}")
    # A warning that only appeared in scrollback would be the same silence this
    # check exists to break, so it is repeated in the summary and on stderr.
    # NOT a failure, deliberately: the heartbeat one cannot be fixed from this
    # repository — it needs an account on a watcher service and a decision about
    # where its notification goes — and a deploy-time check that is permanently
    # red for a known reason stops being read, which this repository has already
    # written down about .gitleaksignore.
    if _WARNINGS:
        print(
            f"\n{len(_WARNINGS)} warning(s) — the configuration is valid and something about the destination is not:",
            file=sys.stderr,
        )
        for msg in _WARNINGS:
            print(f"  - {msg.splitlines()[0]}", file=sys.stderr)
    return 0


def self_test() -> int:
    """A throwaway repository and a faked `docker exec`, and a verdict for each.

    #214's shape gets a fixture that must FAIL: a receiver whose url_file
    nothing renders. So do an empty rendered file, and each heartbeat
    destination that cannot detect absence or dies with the house. The clean
    case passes beside them, so a checker that stopped matching shows here.
    """
    import contextlib
    import io
    import tempfile
    import types

    global REPO
    failed = 0

    def check(name: str, expected: object, got: object) -> None:
        nonlocal failed
        if got == expected:
            print(f"{GREEN}  PASS{RESET} {name}")
        else:
            print(f"{RED}  FAIL{RESET} {name}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    def reset() -> None:
        _FAILURES.clear()
        _WARNINGS.clear()

    def run_main(*argv: str) -> tuple[int, int, int]:
        """(exit code, failures, warnings) of main() with these arguments."""
        reset()
        saved_argv = sys.argv
        sys.argv = ["check_alert_channels.py", *argv]
        try:
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                code = main()
        except SystemExit as exc:
            code = exc.code if isinstance(exc.code, int) else 2
        finally:
            sys.argv = saved_argv
        return code, len(_FAILURES), len(_WARNINGS)

    yaml_two = (
        "receivers:\n"
        "  - name: urgent\n"
        "    webhook_configs:\n"
        "      - url_file: /etc/alertmanager/secrets/urgent_url\n"
        "  - name: ntfy\n"
        "    webhook_configs:\n"
        "      - http_config:\n"
        "          authorization:\n"
        "            credentials_file: /etc/alertmanager/secrets/ntfy_token\n"
        "# see secrets/observability.sops.yaml for where these come from\n"
    )

    def render(*pairs: str) -> str:
        lines = "\n".join(f'  "{pair}"' for pair in pairs)
        return f"#!/usr/bin/env bash\nAM_CHANNELS=(\n{lines}\n)\n"

    saved_repo = REPO
    try:
        with tempfile.TemporaryDirectory() as tmp:
            REPO = pathlib.Path(tmp)
            (REPO / "scripts").mkdir()
            am = REPO / "stacks/est/alertmanager"
            am.mkdir(parents=True)
            (REPO / "stacks/est/compose.yaml").write_text(
                "services:\n  alertmanager:\n    image: x\n", encoding="utf-8"
            )
            (REPO / "stacks/quiet").mkdir()
            (REPO / "stacks/quiet/compose.yaml").write_text("services:\n  loki:\n    image: x\n", encoding="utf-8")
            (am / "alertmanager.yaml").write_text(yaml_two, encoding="utf-8")
            render_sh = REPO / "scripts/render-config.sh"

            render_sh.write_text(render("URGENT_URL:urgent_url", "NTFY_TOKEN:ntfy_token"), encoding="utf-8")
            check(
                "url_file and credentials_file are both read, and prose is not",
                ({"urgent_url", "ntfy_token"}, {"urgent_url", "ntfy_token"}),
                declared("est"),
            )
            check("a config that matches the render passes", (0, 0, 0), run_main("est"))

            render_sh.write_text(render("URGENT_URL:urgent_url"), encoding="utf-8")
            check("a url_file nothing renders fails (#214)", (1, 1, 0), run_main("est"))
            render_sh.write_text(
                render("URGENT_URL:urgent_url", "NTFY_TOKEN:ntfy_token", "SPARE_URL:spare_url"), encoding="utf-8"
            )
            check("a rendered file no receiver reads fails", (1, 1, 0), run_main("est"))

            render_sh.write_text(render("URGENT_URL:urgent_url", "NTFY_TOKEN:ntfy_token"), encoding="utf-8")
            rendered = am / ".rendered"
            rendered.mkdir()
            (rendered / "urgent_url").write_text("https://example.invalid/x", encoding="utf-8")
            (rendered / "ntfy_token").write_text("", encoding="utf-8")
            check("an EMPTY rendered file fails under --files", (1, 1, 0), run_main("--files", "est"))
            (rendered / "ntfy_token").write_text("tk_x", encoding="utf-8")
            check("non-empty rendered files pass under --files", (0, 0, 0), run_main("--files", "est"))
            (rendered / "ntfy_token").unlink()
            check("a missing rendered file fails under --files", (1, 1, 0), run_main("--files", "est"))

            check("a stack with no alertmanager has nothing to check", (0, 0, 0), run_main("quiet"))
            (am / "alertmanager.yaml").write_text("receivers:\n  - name: inline\n", encoding="utf-8")
            check("a config that names no url_file at all stops", 1, run_main("est")[0] != 0)
    finally:
        REPO = saved_repo

    # The heartbeat's destination, with `docker exec cat` faked.
    real_run = subprocess.run

    def heartbeat(url: str | None) -> tuple[int, int]:
        reset()

        def fake(*_args, **_kwargs):
            if url is None:
                return types.SimpleNamespace(returncode=1, stdout="", stderr="no such file")
            return types.SimpleNamespace(returncode=0, stdout=url + "\n", stderr="")

        subprocess.run = fake
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                check_heartbeat_destination("alertmanager", "heartbeat_url")
        finally:
            subprocess.run = real_run
        return len(_FAILURES), len(_WARNINGS)

    check("a watcher that expects pings passes", (0, 0), heartbeat("https://hc-ping.com/uuid"))
    check("a self-hosted Uptime Kuma is known by its path", (0, 0), heartbeat("https://kuma.example/api/push/abc"))
    check("a push service cannot detect absence, and warns (#359)", (0, 1), heartbeat("https://ntfy.sh/topic"))
    # And says why: an unknown host also warns once, so the count alone would
    # not notice a push service being taken for one.
    check("the push warning names it as a push service", True, "PUSH service" in " ".join(_WARNINGS))
    check(
        "a destination inside the house fails (#408)",
        (1, 0),
        heartbeat("https://ntfy.matrix.elysium/heartbeat"),
    )
    check("something that is not a URL fails", (1, 0), heartbeat("not a url"))
    check("an unknown host warns rather than passes", (0, 1), heartbeat("https://pings.example.org/x"))
    check("an unreadable file warns", (0, 1), heartbeat(None))
    reset()
    return failed


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main())
