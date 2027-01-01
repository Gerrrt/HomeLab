#!/usr/bin/env python3
"""Assert every container image this repository runs comes from compose.yaml.

`make backup` used to run a bare `alpine` — no tag, no digest — and it survived
every image check CI had, because all three are pattern matches and the defect
was the *absence* of a pattern:

  * the floating-tag check greps for a literal `:latest`, and a bare `alpine`
    has no tag to match;
  * the duplication check greps for `prom/` and `grafana/` prefixes, and
    `alpine` has neither;
  * the digest check reads `image:` lines out of compose.yaml, and a shell
    recipe is not compose.yaml.

That is #65. A grep cannot see a missing pin, so this parses instead.

The rule
--------
Every `docker run`, `docker pull` and `docker create` must carry, among its
arguments, at least one standalone token that resolves to scripts/image-for.sh:
either `$NAME`/`${NAME}` for a NAME assigned on a statement that mentions
image-for.sh in the same file, or an inline `$(... image-for.sh ...)`.

Scope is the Makefile, the workflows, every tracked *.sh, and the fenced shell
blocks of every tracked *.md, a stack's README included. A runbook is a shell recipe that a human executes, and
docs/runbooks/add-monitored-device.md pinned `grafana/alloy` by hand for exactly
as long as nothing checked it — the same argument check_docs.py makes for
extending CI into prose (#73).

Why traceability rather than "the image operand must be a variable"
-------------------------------------------------------------------
Two reasons, and the first is the important one.

`IMG=alpine` followed by `docker run "$IMG"` passes "must be a variable" and is
the identical defect. So is `IMG=alpine:3.22@sha256:...` — a digest written
anywhere but compose.yaml is one Dependabot cannot bump and `make pin-digests`
cannot re-resolve, which is the whole argument in the header of image-for.sh.
Tracing the name back to image-for.sh is what closes those; being a variable
closes nothing.

Second, identifying "the image operand" positionally requires a table of which
`docker run` flags consume a value (-v, --entrypoint, -w, --user, --network,
--security-opt, --mount, ...), maintained against Docker's CLI forever, where an
unknown value-taking flag silently becomes a false positive. It is already
broken here: the first positional in scripts/snmp-generate.sh is `"${flags[@]}"`,
a bash array. Requiring a traced token *somewhere* in the command needs no such
table.

The cost is that `docker run --label "from=$PROM_IMAGE" alpine tar` would pass.
That takes deliberate effort; the job of this check is to make the accident
impossible.

Known limits, stated rather than engineered away
------------------------------------------------
File scope is coarser than shell scope: a name traced in one workflow job
satisfies a use in another, which would fail loudly at run time with an empty
image argument. The trace does not verify image-for.sh was asked for a real
service; image-for.sh already exits 1 on that. restore-volumes.sh takes its
archiver from the backup manifest and only falls back to image-for.sh — that is
correct, because the manifest value was itself written from image-for.sh, and it
is the one place "same file" is doing real work. A heredoc body is parsed as
shell and would be flagged; a quoted string is a single token and would not.
podman and nerdctl are out of scope.

The socket rule
---------------
A `docker run` that binds /var/run/docker.sock must run the socket proxy: an
image traced to `image-for.sh docker-socket-proxy`, through a variable. `:ro`
on the socket does not stop POST /containers/create, so anything else holding
it is root on the host. check_compose_health.py asks the same question of the
compose files; this asks it of the shell, where deploy-agent.sh started
oracle's Alloy with the socket for months after #193 and #836 had taken it off
every compose-managed collector, because nothing that read shell looked.

The shared-config rule
----------------------
An image that mounts another stack's config must carry that stack's exact
pin: scratch's velociraptor against soc's, and every grafana/alloy against
observability's, because all of them mount ../observability/alloy/. CI's
`alloy fmt` resolves only observability's pin, so a half-merged pair of
Dependabot bumps would have validated the config on one release and run it on
another, green (#848). The pairs are read off the mounts; see
shared_config_pairs().

The network rule
----------------
Every `docker run` and `docker create` must pass `--network` (or `--net`)
explicitly. `none` is the expected value for anything that only reads the
checkout or a volume; anything else — `bridge`, `host`, a named network — is
allowed, but it is then a choice that shows up in the diff rather than
Docker's default. That default is a network, and a tool reading a fork PR's
files with a parsing bug should have nothing to reach (#1001, #1013). The
convention was held only by comments in lint.sh and validate.sh, and CI's
promtool, amtool and alloy steps were missed (#1178). `docker pull` is
exempt: it has no container to attach. As with the image rule, a `--network`
token is looked for anywhere among the arguments, so `-e --network` would pass;
that takes deliberate effort, and refusing it would need the flag table the
section above declines to keep.

Read-only mounts are not checked mechanically. Mount syntax varies
(`-v a:b:ro`, `--mount ...,readonly`), and some runs write by design
(restore-volumes.sh, ensure-textfile-dir.sh), so `:ro` stays a review point.

There is deliberately no ignore mechanism. If a case needs one, the rule is
wrong — see the .gitleaksignore argument in the docstring of check_docs.py.

The built-image rule
--------------------
A service may be built on its host from a Dockerfile in its stack (ADR-0147)
instead of pulled. Such a service carries `build:` and no `image:`: an
`image:` beside `build:` names what Compose would try to pull first, and is
not pinned by anything. What is pinned is the base. Every `FROM` in a
Dockerfile under stacks/ must carry a digest, as an `image:` must, because
that line is what Dependabot bumps and what scan-images.sh scans. The packages
the Dockerfile installs on top are outside every check here, which ADR-0147
accepts and says why. The FROM lines read are those of every file named
`Dockerfile` under stacks/ and of every file a `build:` names as its
`dockerfile:`, whatever it is called.

The SOC agent rule
------------------
An agent may not be newer than its server. AGENT_PINS names the three pins:
garuda's Wazuh .deb in stacks/soc/linux-agents.yaml, and the Wazuh and
Velociraptor MSIs in ansible/roles/soc_agents/defaults/main.yml. One bumped
past its server's tag in stacks/soc/compose.yaml fails here, and so does one
that cannot be read.

Older is allowed, because the server has to move first: the Velociraptor MSI
is built by the new server, which deploys from main, so failing an older agent
would block every server bump. scripts/check_tool_versions.py fails it weekly
instead.

Usage: scripts/check_image_pins.py
"""

from __future__ import annotations

import pathlib
import re
import subprocess
import sys
import tempfile
from collections.abc import Iterator
from typing import NamedTuple

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()

REPO = pathlib.Path(__file__).resolve().parent.parent

RESOLVER = "image-for.sh"
# Stands in for a $( ... image-for.sh ... ) that has been lifted out of a line.
# A bare word, so the tokenizer yields it as its own argument.
RESOLVED = "\x00IMAGE_FOR\x00"
SUBST = "\x00SUBST\x00"

WORKFLOW_GLOBS = (".github/workflows/*.yml", ".github/workflows/*.yaml")
SHELL_FENCES = {"bash", "sh", "shell", "console"}

# Only run/pull/create: they are the verbs that fetch and execute an image.
# `docker compose` reads compose.yaml and needs no check of its own, and
# `docker image inspect` neither pulls nor runs.
SUBCOMMANDS = {"run", "pull", "create"}
# `docker container run`, `docker image pull` — the long forms of the same verbs.
MANAGEMENT = {"container", "image"}
# The handful of *global* flags that take a value. Unlike `docker run`'s flags
# this set is small and stable, and getting it wrong only skips an invocation.
GLOBAL_VALUE_FLAGS = {
    "--context",
    "--config",
    "--host",
    "-H",
    "--log-level",
    "-l",
    "--tlscacert",
    "--tlscert",
    "--tlskey",
}

VAR = re.compile(r"^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$")
ASSIGN = re.compile(
    r"""(?:^|[\s;&|("'])
        (?:export\s+|local\s+|declare\s+(?:-\w+\s+)*)?
        ([A-Za-z_][A-Za-z0-9_]*)=""",
    re.VERBOSE,
)
# A Make expansion, but never the `$$(` that escapes a shell substitution.
MAKE_REF = re.compile(r"(?<!\$)\$\(([A-Za-z_][A-Za-z0-9_]*)\)")
MAKE_ASSIGN = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*[:?+]?=\s*(.*)$")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})\s*([A-Za-z0-9_+-]*)")


class Line(NamedTuple):
    """One logical (continuation-joined) line of shell."""

    lineno: int
    text: str
    context: str


# ---------------------------------------------------------------------------
# Readers — each source kind becomes a list of logical lines
# ---------------------------------------------------------------------------
def join_continuations(numbered: list[tuple[int, str]], context: str = "") -> list[Line]:
    """Join backslash-continued lines, keeping the first one's number."""
    out: list[Line] = []
    buf, start = "", 0
    for lineno, text in numbered:
        if not buf:
            start = lineno
        if text.endswith("\\"):
            buf += text[:-1] + " "
            continue
        out.append(Line(start, buf + text, context))
        buf = ""
    if buf:
        out.append(Line(start, buf, context))
    return out


def shell_lines(text: str) -> list[Line]:
    return join_continuations(list(enumerate(text.splitlines(), 1)))


def makefile_lines(text: str) -> list[Line]:
    """Recipe lines only, with Make expansions resolved before shell parsing.

    A variable definition is not a command, so only tab-indented recipe lines
    are in scope. Order matters twice over: Make's `$(NAME)` is expanded before
    `$$` is collapsed to `$`, or a `$$(cmd ...)` substitution is mangled into a
    Make reference and lost.
    """
    variables: dict[str, str] = {}
    for raw in text.splitlines():
        match = MAKE_ASSIGN.match(raw)
        if match:
            variables.setdefault(match.group(1), match.group(2).strip())
    for _ in range(5):  # resolve references between variables, bounded
        for name, value in list(variables.items()):
            variables[name] = MAKE_REF.sub(lambda m: variables.get(m.group(1), m.group(0)), value)

    numbered = []
    for lineno, raw in enumerate(text.splitlines(), 1):
        if not raw.startswith("\t"):
            continue
        line = raw[1:].lstrip().lstrip("@-+")
        # Expanded rather than blanked, so a future `$(DOCKER) run` is not a
        # blind spot. An unknown reference becomes an opaque word.
        line = MAKE_REF.sub(lambda m: variables.get(m.group(1), "MAKEVAR"), line)
        numbered.append((lineno, line.replace("$$", "$")))
    return join_continuations(numbered)


def _walk_runs(node, name: str = "") -> Iterator[tuple[object, str]]:
    """Yield every `run:` scalar node in a workflow, with its step name."""
    if isinstance(node, yaml.MappingNode):
        label = name
        for key, value in node.value:
            if getattr(key, "value", None) == "name" and isinstance(value, yaml.ScalarNode):
                label = value.value
        for key, value in node.value:
            if getattr(key, "value", None) == "run" and isinstance(value, yaml.ScalarNode):
                yield value, label
            else:
                yield from _walk_runs(value, label)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            yield from _walk_runs(item, name)


def workflow_lines(path: pathlib.Path) -> list[Line]:
    """Let PyYAML own block-scalar parsing — indentation and style are its job."""
    out: list[Line] = []
    root = yaml.compose(path.read_text(encoding="utf-8"))
    if root is None:
        return out
    for node, name in _walk_runs(root):
        # start_mark is the `run:` line itself. A block scalar's content starts
        # on the line after it; an inline scalar starts on it.
        base = node.start_mark.line + (2 if node.style in ("|", ">") else 1)
        numbered = [(base + i, t) for i, t in enumerate(node.value.splitlines())]
        out.extend(join_continuations(numbered, context=name))
    return out


def markdown_lines(text: str) -> list[Line]:
    """Fenced shell blocks only. Prose that merely names a command is not one."""
    out: list[Line] = []
    fence, numbered = "", []
    for lineno, raw in enumerate(text.splitlines(), 1):
        match = FENCE.match(raw)
        if fence:
            if match and match.group(1).startswith(fence):
                out.extend(join_continuations(numbered))
                fence, numbered = "", []
            else:
                numbered.append((lineno, raw))
        elif match and match.group(2).lower() in SHELL_FENCES:
            fence = match.group(1)
    out.extend(join_continuations(numbered))
    return out


# ---------------------------------------------------------------------------
# Shell parsing
# ---------------------------------------------------------------------------
def statements(text: str) -> list[str]:
    """Split on `;`, `&&` and `||` at paren depth zero, outside quotes.

    Statement granularity is load-bearing for the trace. The snmp-generate
    recipe is a single forty-line continued logical line; tracing it whole would
    mark every variable it assigns as coming from image-for.sh, which would let
    an unpinned image in through the same recipe.
    """
    out, cur, quote, depth, i = [], "", "", 0, 0
    while i < len(text):
        ch = text[i]
        if quote:
            cur += ch
            if ch == quote:
                quote = ""
            i += 1
            continue
        if ch in "\"'":
            quote, cur = ch, cur + ch
        elif ch == "(":
            depth, cur = depth + 1, cur + ch
        elif ch == ")":
            depth, cur = max(0, depth - 1), cur + ch
        elif depth == 0 and ch == ";":
            out.append(cur)
            cur = ""
        elif depth == 0 and text[i : i + 2] in ("&&", "||"):
            out.append(cur)
            cur, i = "", i + 2
            continue
        else:
            cur += ch
        i += 1
    out.append(cur)
    return [s for s in out if s.strip()]


def extract_substs(text: str) -> tuple[list[str], str]:
    """Lift every `$( )` body out as its own line to be parsed in its own right.

    A body that mentions image-for.sh collapses to RESOLVED, so the inline form
    `docker run ... "$(./scripts/image-for.sh archiver)" ...` — which
    docs/runbooks/restore-the-stack.md already uses — satisfies the rule
    directly rather than needing a variable to hold it.
    """
    inner: list[str] = []
    out, i = "", 0
    while i < len(text):
        if text.startswith("$(", i):
            depth, j = 1, i + 2
            while j < len(text) and depth:
                if text[j] == "(":
                    depth += 1
                elif text[j] == ")":
                    depth -= 1
                j += 1
            body = text[i + 2 : j - 1] if depth == 0 else text[i + 2 :]
            nested, flat = extract_substs(body)
            inner.extend(nested)
            inner.append(flat)
            out += RESOLVED if RESOLVER in body else SUBST
            i = j
            continue
        out += text[i]
        i += 1
    return inner, out


def segments(text: str) -> list[list[str]]:
    """Tokenize into pipeline/list segments, quote-aware.

    `{` and `}` are deliberately not separators. Treating them as such splits
    `${#vars[@]}` into `$` and a bare `#`, a naive comment rule then swallows
    the rest of the line, and the snmp-generate invocation disappears from the
    check entirely — a green run that examined nothing.
    """
    segs: list[list[str]] = []
    toks: list[str] = []
    cur, quote, started, i = "", "", False, 0

    def flush_token() -> None:
        nonlocal cur, started
        if cur or started:
            toks.append(cur)
        cur, started = "", False

    def flush_segment() -> None:
        nonlocal toks
        flush_token()
        if toks:
            segs.append(toks)
        toks = []

    while i < len(text):
        ch = text[i]
        if quote:
            if ch == quote:
                quote = ""
            elif ch == "\\" and quote == '"' and i + 1 < len(text):
                cur += text[i + 1]
                i += 2
                continue
            else:
                cur += ch
            i += 1
            continue
        if ch in "\"'":
            quote, started = ch, True
        elif ch == "\\" and i + 1 < len(text):
            cur, started = cur + text[i + 1], True
            i += 2
            continue
        elif ch == "#" and not cur and not started:
            break  # a comment, only ever at a word boundary
        elif ch.isspace():
            flush_token()
        elif ch in "|;&":
            flush_segment()
            while i < len(text) and text[i] in "|;&":
                i += 1
            continue
        elif ch in "()":
            flush_segment()
        else:
            cur, started = cur + ch, True
        i += 1
    flush_segment()
    return segs


def invocation(tokens: list[str]) -> tuple[str, list[str]] | None:
    """Return the verb and arguments of a `docker run|pull|create`, or None.

    The subcommand must follow `docker` adjacently, past global flags and an
    optional container/image management word. That is what keeps
    `docker compose run` out — compose reads compose.yaml, so it needs no check.
    """
    for i, tok in enumerate(tokens):
        if tok.rsplit("/", 1)[-1] != "docker":
            continue
        j = i + 1
        while j < len(tokens):
            tok = tokens[j]
            if tok.startswith("-"):
                j += 2 if tok in GLOBAL_VALUE_FLAGS else 1
            elif tok in MANAGEMENT:
                j += 1
            else:
                break
        if j < len(tokens) and tokens[j] in SUBCOMMANDS:
            return tokens[j], tokens[j + 1 :]
        return None
    return None


# ---------------------------------------------------------------------------
def traced_names(lines: list[Line]) -> set[str]:
    """Names assigned on a statement that mentions image-for.sh."""
    traced: set[str] = set()
    for line in lines:
        for statement in statements(line.text):
            if RESOLVER in statement:
                traced.update(m.group(1) for m in ASSIGN.finditer(statement))
    # One fixpoint pass, so renaming through an intermediate stays traced.
    for _ in range(3):
        for line in lines:
            for statement in statements(line.text):
                match = ASSIGN.search(statement)
                if not match or match.group(1) in traced:
                    continue
                rest = statement[match.end() :].strip().strip("\"'")
                ref = VAR.match(rest)
                if ref and ref.group(1) in traced:
                    traced.add(match.group(1))
    return traced


DOCKER_SOCKETS = ("/var/run/docker.sock", "/run/docker.sock")
SOCKET_DIRS = ("/run", "/var/run")
PROXY_SERVICE = "docker-socket-proxy"


# `docker run` flags that take no value, so the image operand can be found for
# the socket rule (#868 review). Incomplete on purpose and safe that way: an
# unlisted boolean flag makes the image read as that flag's value, the next
# positional is taken as the image instead, the exemption misses, and the run is
# FLAGGED. A wrong guess here can only refuse a run, never wave one through.
RUN_BOOLEAN_FLAGS = {
    "-d",
    "--detach",
    "--rm",
    "-i",
    "--interactive",
    "-t",
    "--tty",
    "-it",
    "--init",
    "--privileged",
    "--read-only",
    "-P",
    "--publish-all",
    "--no-healthcheck",
    "--oom-kill-disable",
    "--sig-proxy",
}


def image_operand(args: list[str]) -> str | None:
    """The image a `docker run` executes: its first positional argument."""
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--":
            return args[i + 1] if i + 1 < len(args) else None
        if a.startswith("-"):
            i += 1 if ("=" in a or a in RUN_BOOLEAN_FLAGS) else 2
            continue
        return a
    return None


def socket_reach(args: list[str]) -> str | None:
    """How a docker run's mounts reach the socket, or None.

    The same three shapes check_compose_health.py refuses (#836 review): the
    socket under either spelling, its directory, or the host's / without a
    --tmpfs over <target>/run. A read-only mount does not stop connect().

    `--mount` is read in every spelling Docker takes: as its own token or as
    `--mount=`, with source/src and target/destination/dst, in any order. A
    mount that names a type other than bind cannot reach a host path.
    """
    tmpfs = set()
    for i, a in enumerate(args):
        if a == "--tmpfs" and i + 1 < len(args):
            tmpfs.add(args[i + 1].split(":")[0].rstrip("/"))
        elif a.startswith("--tmpfs="):
            tmpfs.add(a.split("=", 1)[1].split(":")[0].rstrip("/"))
    for i, a in enumerate(args):
        spec = None
        if a in ("-v", "--volume") and i + 1 < len(args):
            spec = args[i + 1].split(":")
        elif a.startswith("--volume="):
            spec = a.split("=", 1)[1].split(":")
        elif a == "--mount" and i + 1 < len(args) or a.startswith("--mount="):
            mount = args[i + 1] if a == "--mount" else a.split("=", 1)[1]
            kv = dict(p.split("=", 1) for p in mount.split(",") if "=" in p)
            if kv.get("type", "bind") == "bind":
                source = kv.get("source", kv.get("src", ""))
                target = kv.get("target", kv.get("destination", kv.get("dst", "")))
                spec = [source, target] if source else None
        if not spec:
            continue
        source = spec[0].rstrip("/") or "/"
        target = (spec[1] if len(spec) > 1 else spec[0]).rstrip("/")
        if source in DOCKER_SOCKETS or source in SOCKET_DIRS:
            return f"binds {source}, which is or holds the Docker socket"
        if source == "/" and f"{target}/run" not in tmpfs:
            return (
                f"binds the host's / at {target} without --tmpfs {target}/run, "
                f"so the Docker socket is at {target}/run/docker.sock"
            )
    return None


NETWORK_FLAGS = ("--network", "--net")


def network_choice(args: list[str]) -> str | None:
    """The network a docker run/create names, or None when it names none."""
    for i, a in enumerate(args):
        if a in NETWORK_FLAGS:
            return args[i + 1] if i + 1 < len(args) else ""
        flag, eq, value = a.partition("=")
        if eq and flag in NETWORK_FLAGS:
            return value
    return None


def proxy_names(lines: list[Line]) -> set[str]:
    """Names assigned from `image-for.sh docker-socket-proxy`."""
    names: set[str] = set()
    for line in lines:
        for statement in statements(line.text):
            if RESOLVER in statement and PROXY_SERVICE in statement:
                names.update(m.group(1) for m in ASSIGN.finditer(statement))
    return names


def check_file(rel: str, lines: list[Line]) -> tuple[list[str], int, int]:
    """Problems, invocations seen, and run/create invocations on --network none."""
    traced = traced_names(lines)
    proxies = proxy_names(lines)
    problems, seen, isolated = [], 0, 0
    for line in lines:
        pending = [line.text]
        while pending:
            inner, flat = extract_substs(pending.pop())
            pending.extend(inner)
            for tokens in segments(flat):
                found = invocation(tokens)
                if found is None:
                    continue
                verb, args = found
                seen += 1
                if verb in ("run", "create"):
                    network = network_choice(args)
                    if network is None:
                        where = f"{rel}:{line.lineno}"
                        if line.context:
                            where += f" ({line.context})"
                        problems.append(
                            f"{where}: this docker {verb} does not state "
                            f"--network. Pass --network none if it only reads "
                            f"files; otherwise name the network it needs "
                            f"(bridge, host, a named one) so the choice is in "
                            f"the diff, not Docker's default (#1178)"
                        )
                    elif network == "none":
                        isolated += 1
                reach = socket_reach(args)
                # The exemption is for the IMAGE being the proxy, not for the
                # proxy's variable appearing somewhere: `-e "$PROXY_IMAGE"`
                # beside a socket mount is a decoy, not a proxy (#868 review).
                image = image_operand(args) or ""
                if reach and not (VAR.match(image) and VAR.match(image).group(1) in proxies):
                    where = f"{rel}:{line.lineno}"
                    problems.append(
                        f"{where}: this docker command {reach}, and is not the "
                        f"socket proxy. `:ro` does not stop connect() or POST "
                        f"/containers/create, so this is root on the host. Use "
                        f"the image from `image-for.sh {PROXY_SERVICE}` for the "
                        f"socket, and mask /run in a rootfs mount (#193, #836)"
                    )
                if any(a == RESOLVED or (VAR.match(a) and VAR.match(a).group(1) in traced) for a in args):
                    continue
                where = f"{rel}:{line.lineno}"
                if line.context:
                    where += f" ({line.context})"
                problems.append(
                    f"{where}: this docker command runs an image that does not "
                    f"come from compose.yaml — resolve it with "
                    f"scripts/image-for.sh, adding a profile-gated stub service "
                    f"to stacks/observability/compose.yaml if the image is not "
                    f"a running one (see the `archiver` service, and #65)"
                )
    return problems, seen, isolated


def sources() -> list[tuple[str, list[Line]]]:
    out: list[tuple[str, list[Line]]] = []
    makefile = REPO / "Makefile"
    out.append(("Makefile", makefile_lines(makefile.read_text(encoding="utf-8"))))
    for glob in WORKFLOW_GLOBS:
        for path in sorted(REPO.glob(glob)):
            out.append((str(path.relative_to(REPO)), workflow_lines(path)))
    return out + tracked_sources(tracked_files(), REPO)


def tracked_sources(files: list[str], root: pathlib.Path) -> list[tuple[str, list[Line]]]:
    """The shell of every *.sh and *.md in `files`, wherever it sits.

    By suffix and not by directory: the scan once stopped at scripts/ and
    docs/, so a stack's README could run an image nothing checked (#2358).
    """
    readers = {".sh": shell_lines, ".md": markdown_lines}
    out = []
    for rel in sorted(files):
        path = root / rel
        reader = readers.get(path.suffix)
        # git still lists a file deleted and not yet committed.
        if reader and path.is_file():
            out.append((rel, reader(path.read_text(encoding="utf-8"))))
    return out


# ---------------------------------------------------------------------------
# The three pattern checks, folded in from ci.yml (#175)
# ---------------------------------------------------------------------------
# These were inline shell in the workflow and unrunnable locally. They belong
# here because this file already owns the argument: the docstring above explains
# why a grep cannot see a *missing* pin, and these three are the greps it is
# explaining. Keeping them beside the parser is what makes that paragraph
# checkable rather than a note about code somewhere else.
#
# Scope is `git ls-files`, not a recursive walk of the working tree. The shell
# versions walked `.`, which is fine in CI's clean checkout and wrong here: this
# repository keeps git worktrees under .claude/worktrees/, so a local run would
# have descended into full copies of itself and reported another branch's
# findings as this one's. Tracked files are also the right question — an
# untracked scratch file pinning :latest harms nobody.

VERSION_PIN = re.compile(
    r"(^|[^a-zA-Z0-9._/-])"
    r"[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*:v?[0-9]+\.[0-9]+"
)
FLOATING = re.compile(r"(^|\s)[a-z0-9._/-]+:latest(\s|$)")
COMMENT = re.compile(r"^\s*#")

PIN_SCAN = ("scripts/", ".github/", "Makefile")
FLOAT_SUFFIXES = (".yaml", ".yml", ".sh")


def tracked_files() -> list[str]:
    out = subprocess.run(["git", "ls-files"], cwd=REPO, capture_output=True, text=True, check=True)
    return out.stdout.splitlines()


def pattern_problems() -> list[str]:
    problems: list[str] = []
    files = tracked_files()

    for rel in files:
        path = REPO / rel
        if not path.is_file():
            continue
        in_pin_scan = rel.startswith(PIN_SCAN) or rel == "Makefile"
        is_float_scan = rel.endswith(FLOAT_SUFFIXES) or rel.endswith("Makefile")
        if not (in_pin_scan or is_float_scan):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for n, line in enumerate(text.splitlines(), 1):
            if COMMENT.search(line):
                continue
            # compose.yaml is where a version is SUPPOSED to live.
            if in_pin_scan and VERSION_PIN.search(line):
                problems.append(
                    f"{rel}:{n} pins an image version outside compose.yaml — resolve it with scripts/image-for.sh"
                )
            if is_float_scan and FLOATING.search(line):
                problems.append(f"{rel}:{n} uses a floating :latest tag — pin an explicit version")
    return problems


def digest_problems() -> list[str]:
    """Every service image in every stack carries a digest.

    A tag is a mutable pointer and a digest is the content hash, so an image
    with only a tag can change what gets deployed without anything in this
    repository changing. Read off the parsed compose file rather than an awk
    over `image:` lines, so a quoted or flow-style value is not a hole.
    """
    problems = []
    composes = sorted(REPO.glob("stacks/*/compose.yaml"))
    if not composes:
        return ["no stacks/*/compose.yaml found — this check has stopped checking"]
    for cf in composes:
        doc = yaml.safe_load(cf.read_text(encoding="utf-8")) or {}
        for name, svc in (doc.get("services") or {}).items():
            image = (svc or {}).get("image")
            if image and "@sha256:" not in image:
                rel = cf.relative_to(REPO)
                problems.append(f"{rel}: {name} image {image} is not pinned by digest — run make pin-digests")
    return problems


# A per-architecture tag, the suffix some registries publish beside the
# multi-arch index: `1.13.1-386`, `0.156.0-amd64`. Optionally after another
# suffix, as in `1.13.1-minimal-386`.
ARCH_TAG = re.compile(r"-(?:386|amd64|arm64|arm|armv[0-9]+|ppc64le|s390x|riscv64)$")


def arch_tag_problems() -> list[str]:
    """No service image is pinned to a single-architecture tag.

    Dependabot parses a numeric suffix as a version segment, so it reads
    `1.13.1-386` as 1.13.1.386, newer than `1.13.1`, and proposes the 32-bit
    x86 image as an upgrade over the multi-arch index (dependabot-core#15718).
    It is a bare manifest, so it pulls without error on amd64 and runs a
    32-bit binary, and nothing else here would notice. It reached main once:
    #811 moved tofu, the binary that proves state encryption, to it.
    `-amd64` and the rest are refused too. They are not Dependabot's mistake,
    but a hand-written one would pin this estate to one CPU just as quietly.
    """
    problems = []
    for cf in sorted(REPO.glob("stacks/*/compose.yaml")):
        doc = yaml.safe_load(cf.read_text(encoding="utf-8")) or {}
        for name, svc in (doc.get("services") or {}).items():
            image = str((svc or {}).get("image") or "")
            ref = image.partition("@")[0]
            tag = ref.rpartition(":")[2] if ":" in ref.rpartition("/")[2] else ""
            if tag and ARCH_TAG.search(tag):
                problems.append(
                    f"{cf.relative_to(REPO)}: {name} image {ref} is a "
                    f"single-architecture tag — pin the multi-arch tag and its "
                    f"index digest (a Dependabot -386 bump is "
                    f"dependabot-core#15718; close it, do not merge it)"
                )
    return problems


def _from_refs(dockerfile: str) -> list[tuple[int, str]]:
    """(line, reference) for every FROM that names an image, not an earlier stage."""
    stages: set[str] = set()
    refs = []
    for n, raw in enumerate(dockerfile.splitlines(), 1):
        words = raw.split()
        if not words or words[0].upper() != "FROM":
            continue
        rest = [w for w in words[1:] if not w.startswith("--")]
        if not rest:
            continue
        ref = rest[0]
        if ref not in stages:
            refs.append((n, ref))
        if len(rest) >= 3 and rest[1].upper() == "AS":
            stages.add(rest[2])
    return refs


def built_image_problems(stacks_root: pathlib.Path | None = None) -> list[str]:
    """A built service has build: and no image:, and every FROM under stacks/ has a digest."""
    root = stacks_root or REPO / "stacks"
    problems = []
    dockerfiles = set(root.glob("**/Dockerfile"))
    for cf in sorted(root.glob("*/compose.yaml")):
        doc = yaml.safe_load(cf.read_text(encoding="utf-8")) or {}
        rel = cf.relative_to(root.parent)
        for name, svc in (doc.get("services") or {}).items():
            build = (svc or {}).get("build")
            if build is None:
                continue
            if (svc or {}).get("image"):
                problems.append(
                    f"{rel}: {name} has both build: and image: — Compose would try to pull "
                    f"{svc['image']} first, and nothing pins it; drop image: (ADR-0147)"
                )
            context = build if isinstance(build, str) else (build or {}).get("context", ".")
            dockerfile = "Dockerfile" if isinstance(build, str) else (build or {}).get("dockerfile", "Dockerfile")
            if not (cf.parent / context / dockerfile).is_file():
                problems.append(f"{rel}: {name} builds from {context}/{dockerfile}, which does not exist")
            else:
                dockerfiles.add(cf.parent / context / dockerfile)
    for df in sorted({d.resolve(): d for d in sorted(dockerfiles)}.values()):
        rel = df.relative_to(root.parent)
        for n, ref in _from_refs(df.read_text(encoding="utf-8")):
            if "@sha256:" not in ref:
                problems.append(f"{rel}:{n} FROM {ref} is not pinned by digest — pin it as compose.yaml would")
            elif ARCH_TAG.search(ref.split("@", 1)[0]):
                problems.append(f"{rel}:{n} FROM {ref} is a single-architecture tag")
    return problems


def _repository(image: str) -> str:
    """An image reference minus its tag and digest: `repo[:tag][@digest]` → `repo`."""
    ref = image.partition("@")[0]
    head, _, last = ref.rpartition("/")
    return f"{head}/{last.partition(':')[0]}" if head else last.partition(":")[0]


def _bind_sources(svc: dict) -> Iterator[str]:
    for vol in (svc or {}).get("volumes") or []:
        if isinstance(vol, str):
            src = vol.split(":", 1)[0]
            if src.startswith((".", "/", "~")):
                yield src
        elif isinstance(vol, dict) and vol.get("type") == "bind" and vol.get("source"):
            yield str(vol["source"])


def shared_config_pairs(stacks: dict[str, dict], root: pathlib.Path) -> tuple[list[str], int]:
    """Images that mount another stack's config must match that stack's pin.

    stacks/scratch mounts ../soc/velociraptor/…, and other stacks' Alloys mount
    ../observability/alloy/config.alloy. Config written for one release and run
    under another answers a different question, and until #848 only discipline
    kept the pairs together: Dependabot opens one PR per directory, and merging
    one of a pair left main green.

    So: for every bind mount whose source lies inside ANOTHER stack's directory,
    every service in that stack with the same image repository must carry the
    identical reference, tag and digest. The pairs come from the mounts rather
    than a list of names, so a new cross-stack mount is covered the day it is
    written. Lab's Prometheus and Grafana mount nothing of observability's, and
    stay free to move on their own (dependabot.yml says why).

    `stacks` maps a stack name to its parsed compose file; `root` is the
    directory those names live under. Returns (problems, pairs compared).
    """
    problems: list[str] = []
    pairs = 0
    root = root.resolve()
    for name, doc in sorted(stacks.items()):
        for svc_name, svc in ((doc or {}).get("services") or {}).items():
            image = str((svc or {}).get("image") or "")
            if not image:
                continue
            owners: set[str] = set()
            for src in _bind_sources(svc):
                path = (root / name / src).resolve()
                try:
                    rel = path.relative_to(root)
                except ValueError:
                    continue
                if rel.parts and rel.parts[0] != name and rel.parts[0] in stacks:
                    owners.add(rel.parts[0])
            for owner in sorted(owners):
                for twin_name, twin in ((stacks[owner] or {}).get("services") or {}).items():
                    twin_image = str((twin or {}).get("image") or "")
                    if _repository(twin_image) != _repository(image):
                        continue
                    pairs += 1
                    if twin_image != image:
                        problems.append(
                            f"stacks/{name}: {svc_name} runs {image} but mounts "
                            f"config from stacks/{owner}, whose {twin_name} runs "
                            f"{twin_image} — the two share that config, so bump "
                            f"both in one PR"
                        )
    return problems, pairs


def shared_config_problems() -> tuple[list[str], int]:
    stacks = {
        cf.parent.name: yaml.safe_load(cf.read_text(encoding="utf-8")) or {}
        for cf in REPO.glob("stacks/*/compose.yaml")
    }
    problems, pairs = shared_config_pairs(stacks, REPO / "stacks")
    if not pairs:
        # Alloy's config alone is mounted across several stacks today. Zero
        # means the parser stopped seeing mounts, not that the estate stopped
        # sharing.
        problems.append("no cross-stack shared-config image pairs found — this check has stopped checking")
    return problems, pairs


# What each SOC agent is pinned at, and the server image it reports to.
AGENT_PINS = (
    ("stacks/soc/linux-agents.yaml", "wazuh_agent_deb_version", "wazuh/wazuh-manager"),
    ("ansible/roles/soc_agents/defaults/main.yml", "soc_agents_wazuh_version", "wazuh/wazuh-manager"),
    (
        "ansible/roles/soc_agents/defaults/main.yml",
        "soc_agents_velociraptor_version",
        "ghcr.io/velocidex/velociraptor-server",
    ),
)


def _version(text: str) -> tuple[int, ...] | None:
    """`X.Y.Z` as numbers, or None for anything else.

    The whole text has to match. stage-agent-msis.sh puts the pin in a file
    name as it is written, and a prerelease is not the release it precedes.
    """
    return tuple(int(x) for x in text.split(".")) if re.fullmatch(r"\d+\.\d+\.\d+", text) else None


def _yaml_doc(path: pathlib.Path) -> dict:
    """The mapping in `path`, or an empty one where there is no such file."""
    return (yaml.safe_load(path.read_text(encoding="utf-8")) or {}) if path.is_file() else {}


def agent_problems(root: pathlib.Path = REPO) -> list[str]:
    """No SOC agent pin is newer than the server compose.yaml runs.

    A pin or a server that cannot be read is a problem too: skipping it would
    turn the check off for that agent when a file or a key is renamed.
    """
    services = (_yaml_doc(root / "stacks/soc/compose.yaml").get("services") or {}).values()
    images = [str((svc or {}).get("image") or "") for svc in services]
    problems = []
    for rel, key, repo in AGENT_PINS:
        agent = _version(str(_yaml_doc(root / rel).get(key) or ""))
        if agent is None:
            problems.append(f"{rel}: {key} is missing or not an X.Y.Z version")
            continue
        servers = [_version(i.partition("@")[0].rpartition(":")[2]) for i in images if _repository(i) == repo]
        if not servers or None in servers:
            problems.append(f"{rel}: {key} has no X.Y.Z {repo} tag in stacks/soc/compose.yaml to be held against")
            continue
        server = min(servers)
        if agent > server:
            problems.append(
                f"{rel}: {key} is {'.'.join(map(str, agent))}, newer than the {repo} tag "
                f"{'.'.join(map(str, server))} — an agent may not be newer than its server"
            )
    return problems


def main() -> int:
    problems, sites, files, isolated = [], 0, 0, 0
    problems.extend(pattern_problems())
    problems.extend(digest_problems())
    problems.extend(arch_tag_problems())
    problems.extend(built_image_problems())
    problems.extend(agent_problems())
    shared, pairs = shared_config_problems()
    problems.extend(shared)
    for rel, lines in sources():
        found, seen, none = check_file(rel, lines)
        problems.extend(found)
        sites += seen
        isolated += none
        files += 1 if seen else 0

    for problem in problems:
        print(f"  {problem}", file=sys.stderr)
    if problems:
        print(
            f"\n{len(problems)} image pin problem(s): a docker command running an "
            f"image from outside compose.yaml, holding the Docker socket or "
            f"not stating its --network, or "
            f"a compose image or Dockerfile FROM without a digest, on a "
            f"single-architecture tag, a built service that also names an image, "
            f"apart from the stack whose config it mounts, or a SOC agent pin "
            f"missing or newer than its server",
            file=sys.stderr,
        )
        return 1

    # The count is the point. A parser that quietly stops matching would
    # otherwise pass this check while examining nothing at all.
    print(
        f"image pins OK — {sites} docker run/pull/create invocation(s) across "
        f"{files} file(s), every image resolved from compose.yaml via "
        f"scripts/image-for.sh and every run/create stating its --network "
        f"({isolated} with none); {pairs} shared-config pin pair(s) identical"
    )
    return 0


def self_test() -> int:
    """The image, socket and network rules against fixture shell, and the file rules on fixture trees."""

    def problems(*text: str, rule: str = "socket proxy") -> int:
        lines = [Line(i + 1, t, "") for i, t in enumerate(text)]
        return sum(rule in p for p in check_file("fixture", lines)[0])

    img = 'IMAGE="$(./scripts/image-for.sh alloy)"'
    proxy = 'PROXY_IMAGE="$(./scripts/image-for.sh docker-socket-proxy)"'
    cases = [
        (
            "a collector holding the socket fails, even :ro",
            1,
            (img, 'docker run -d -v /var/run/docker.sock:/var/run/docker.sock:ro "$IMAGE"'),
        ),
        (
            "the --mount form fails the same way",
            1,
            (img, 'docker run -d --mount type=bind,source=/var/run/docker.sock,target=/s "$IMAGE"'),
        ),
        (
            "and as one --mount= token with src and dst",
            1,
            (img, 'docker run -d --mount=type=bind,src=/var/run/docker.sock,dst=/s "$IMAGE"'),
        ),
        (
            "and with the type last and destination spelled out",
            1,
            (img, 'docker run -d --mount src=/run/docker.sock,destination=/s,type=bind "$IMAGE"'),
        ),
        (
            "a tmpfs --mount is not a bind of anything",
            0,
            (img, 'docker run -d --mount type=tmpfs,destination=/var/run "$IMAGE"'),
        ),
        (
            "the proxy, traced by service, may hold it",
            0,
            (proxy, 'docker run -d -v /var/run/docker.sock:/var/run/docker.sock:ro "$PROXY_IMAGE"'),
        ),
        (
            "any other traced image may not, whatever its variable is called",
            1,
            (
                'PROXY_IMAGE="$(./scripts/image-for.sh alloy)"',
                'docker run -d -v /var/run/docker.sock:/var/run/docker.sock:ro "$PROXY_IMAGE"',
            ),
        ),
        (
            "a run without the socket is not this rule's business",
            0,
            (img, 'docker run -d -v /var/log:/var/log:ro "$IMAGE"'),
        ),
        (
            "/run/docker.sock is the same socket",
            1,
            (img, 'docker run -d -v /run/docker.sock:/var/run/docker.sock "$IMAGE"'),
        ),
        ("the host's / without /run masked reaches the socket", 1, (img, 'docker run -d -v /:/rootfs:ro "$IMAGE"')),
        (
            "the host's / with --tmpfs <target>/run is fine",
            0,
            (img, 'docker run -d -v /:/rootfs:ro --tmpfs /rootfs/run:size=64k "$IMAGE"'),
        ),
        (
            "the proxy's variable as a decoy -e value does not exempt a socket mount",
            1,
            (img, proxy, 'docker run -d -e "$PROXY_IMAGE" -v /var/run/docker.sock:/var/run/docker.sock "$IMAGE"'),
        ),
        (
            "nor as a --label value",
            1,
            (img, proxy, 'docker run -d --label "$PROXY_IMAGE" -v /var/run/docker.sock:/s "$IMAGE"'),
        ),
        (
            "nor inside an -e assignment",
            1,
            (img, proxy, 'docker run -e DECOY="$PROXY_IMAGE" -v /var/run/docker.sock:/var/run/docker.sock "$IMAGE"'),
        ),
        (
            "the real proxy run, flag for flag as deploy-agent.sh writes it, passes",
            0,
            (
                proxy,
                (
                    "docker run -d --name alloy-socket-proxy --network alloy --restart unless-stopped "
                    "--cap-drop ALL --security-opt no-new-privileges:true --memory 64m --memory-swap 64m "
                    "--log-driver json-file --log-opt max-size=10m -e CONTAINERS=1 -e POST=0 "
                    '-v /var/run/docker.sock:/var/run/docker.sock:ro "$PROXY_IMAGE"'
                ),
            ),
        ),
        ("a mask at the wrong path does not count", 1, (img, 'docker run -d -v /:/rootfs:ro --tmpfs /run "$IMAGE"')),
    ]
    failed = 0
    for name, want, text in cases:
        got = problems(*text)
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got}, expected {want})"))

    # The network rule (#1178).
    network_cases = [
        ("a docker run with no --network fails", 1, (img, 'docker run --rm -v "$PWD:/repo:ro" "$IMAGE" fmt')),
        ("a docker create with no --network fails", 1, (img, 'docker create --name x "$IMAGE"')),
        ("the long form `docker container run` is the same verb", 1, (img, 'docker container run --rm "$IMAGE"')),
        ("--network none passes", 0, (img, 'docker run --rm --network none -v "$PWD:/repo:ro" "$IMAGE" fmt')),
        ("--network=host is a stated choice and passes", 0, (img, 'docker run --rm --network=host "$IMAGE"')),
        ("--net bridge is a stated choice and passes", 0, (img, 'docker run --rm --net bridge "$IMAGE"')),
        ("a named network passes", 0, (img, 'docker run -d --network alloy "$IMAGE"')),
        ("docker pull has no container to attach", 0, (img, 'docker pull "$IMAGE"')),
        ("docker compose run reads compose.yaml and is not checked", 0, ("docker compose run --rm alloy",)),
    ]
    # The image rule (#65): an image must trace to image-for.sh.
    untraced = "does not come from compose.yaml"
    image_cases = [
        ("a bare image fails", 1, ("docker run --rm --network none alpine true",)),
        ("a variable that is not traced fails", 1, ("IMG=alpine", 'docker run --rm --network none "$IMG" true')),
        ("a traced variable passes", 0, (img, 'docker run --rm --network none "$IMAGE" true')),
        ("an inline image-for.sh passes", 0, ('docker run --rm --network none "$(./scripts/image-for.sh alloy)"',)),
        ("docker pull of a bare image fails", 1, ("docker pull alpine",)),
    ]
    for name, want, text in image_cases:
        got = problems(*text, rule=untraced)
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got}, expected {want})"))
    fenced = "Run:\n\n```bash\ndocker run --rm --network none alpine true\n```\n\nnot `docker run alpine` in prose\n"
    got = sum(untraced in p for p in check_file("fixture.md", markdown_lines(fenced))[0])
    failed += got != 1
    print(
        f"  {'PASS' if got == 1 else 'FAIL'} a fenced block is read and prose is not"
        + ("" if got == 1 else f" (got {got})")
    )
    # The scope: by suffix, in any directory (#2358).
    with tempfile.TemporaryDirectory() as tmp:
        tree = pathlib.Path(tmp)
        (tree / "stacks" / "demo").mkdir(parents=True)
        (tree / "stacks/demo/README.md").write_text(fenced, encoding="utf-8")
        (tree / "stacks/demo/smoke.sh").write_text("docker run alpine\n", encoding="utf-8")
        (tree / "stacks/demo/notes.txt").write_text("docker run alpine\n", encoding="utf-8")
        listed = [f"stacks/demo/{name}" for name in ("README.md", "smoke.sh", "notes.txt", "deleted.md")]
        scanned = {rel: check_file(rel, lines)[1] for rel, lines in tracked_sources(listed, tree)}
    ok = scanned == {"stacks/demo/README.md": 1, "stacks/demo/smoke.sh": 1}
    failed += not ok
    print(f"  {'PASS' if ok else 'FAIL'} a stack's README and its shell are scanned" + ("" if ok else f" ({scanned})"))

    for name, want, text in network_cases:
        got = problems(*text, rule="--network")
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got}, expected {want})"))

    # The shared-config rule, on parsed compose dicts rather than files. The
    # root is never read, only resolved against, so any path will do.
    a = "grafana/alloy:v1@sha256:" + "a" * 64
    b = "grafana/alloy:v1@sha256:" + "b" * 64
    prom_a = "prom/prometheus:v3@sha256:" + "a" * 64
    prom_b = "prom/prometheus:v3@sha256:" + "b" * 64

    def stacks(
        sensor_image: str,
        mount: str = "../observability/alloy/config.alloy:/etc/alloy/config.alloy:ro",
        lab_prom: str = prom_a,
    ) -> dict:
        return {
            "observability": {
                "services": {
                    "alloy": {"image": a, "volumes": ["./alloy/config.alloy:/etc/alloy/config.alloy:ro"]},
                    "prometheus": {"image": prom_a},
                }
            },
            "sensor": {"services": {"alloy": {"image": sensor_image, "volumes": [mount]}}},
            "lab": {
                "services": {"prometheus": {"image": lab_prom, "volumes": ["../../certificates/ca.pem:/etc/ca.pem:ro"]}}
            },
        }

    shared_cases = [
        ("matching Alloy pins across a shared config pass", (0, 1), stacks(a)),
        ("a mismatched Alloy digest fails", (1, 1), stacks(b)),
        (
            "the long bind syntax is read the same way",
            (1, 1),
            stacks(
                b,
                {"type": "bind", "source": "../observability/alloy/config.alloy", "target": "/etc/alloy/config.alloy"},
            ),
        ),
        (
            "an Alloy mounting nothing of another stack's is free",
            (0, 0),
            stacks(b, "./alloy/config.alloy:/etc/alloy/config.alloy:ro"),
        ),
        ("lab and observability Prometheus may differ; they share no config", (0, 1), stacks(a, lab_prom=prom_b)),
    ]
    root = pathlib.Path("/nonexistent/stacks")
    for name, want, fixture in shared_cases:
        found, pairs = shared_config_pairs(fixture, root)
        got = (len(found), pairs)
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got}, expected {want})"))

    # The built-image rule (ADR-0147), on fixture directories.
    pinned = "debian:13-slim@sha256:" + "a" * 64
    built_cases = [
        ("a built service with a pinned FROM passes", 0, {"build": "./tool"}, f"FROM {pinned}\n"),
        ("build: with image: fails", 1, {"build": "./tool", "image": "local/tool:1"}, f"FROM {pinned}\n"),
        ("a FROM without a digest fails", 1, {"build": "./tool"}, "FROM debian:13-slim\n"),
        ("a missing Dockerfile fails", 1, {"build": {"context": "./tool", "dockerfile": "Nope"}}, f"FROM {pinned}\n"),
        (
            "a later stage FROM an earlier one is not an image",
            0,
            {"build": "./tool"},
            f"FROM --platform=linux/amd64 {pinned} AS base\nFROM base\n",
        ),
        ("a lowercase unpinned from fails", 1, {"build": "./tool"}, "from alpine:3\n"),
    ]
    built_cases.append(
        (
            "an unpinned FROM in a dockerfile: of another name fails",
            1,
            {"build": {"context": "./tool", "dockerfile": "Dockerfile.x"}},
            "FROM alpine:3\n",
        )
    )
    for name, want, svc, dockerfile in built_cases:
        with tempfile.TemporaryDirectory() as tmp:
            st = pathlib.Path(tmp) / "stacks" / "demo"
            (st / "tool").mkdir(parents=True)
            named = svc["build"].get("dockerfile") if isinstance(svc["build"], dict) else None
            (st / "tool" / ("Dockerfile.x" if named == "Dockerfile.x" else "Dockerfile")).write_text(
                dockerfile, encoding="utf-8"
            )
            (st / "compose.yaml").write_text(yaml.safe_dump({"services": {"tool": svc}}), encoding="utf-8")
            got = len(built_image_problems(st.parent))
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got}, expected {want})"))

    # The SOC agent rule, on fixture trees: every pin level with its server,
    # then one pin or one server changed. The mapping is written out here and
    # not read from AGENT_PINS, so an entry dropped from that table or pointed
    # at the wrong server fails these rows. The two servers run different
    # versions for the same reason.
    linux, role = "stacks/soc/linux-agents.yaml", "ansible/roles/soc_agents/defaults/main.yml"
    wazuh, velociraptor = "wazuh/wazuh-manager", "ghcr.io/velocidex/velociraptor-server"
    tags = {wazuh: "5.0.9", velociraptor: "0.77.9"}
    expected = [
        (linux, "wazuh_agent_deb_version", wazuh, "5.0.8", "5.0.10"),
        (role, "soc_agents_wazuh_version", wazuh, "5.0.8", "5.0.10"),
        (role, "soc_agents_velociraptor_version", velociraptor, "0.77.8", "0.77.10"),
    ]

    def agent_tree(root: pathlib.Path, pins: dict[str, str | None], servers: dict[str, str | None]) -> None:
        files: dict[str, dict] = {linux: {}, role: {}}
        for rel, key, repo, _, _ in expected:
            version = pins.get(key, tags[repo])
            files[rel].update({key: version} if version else {})
        images = {repo: tag for repo, tag in (tags | servers).items() if tag}
        files["stacks/soc/compose.yaml"] = {
            "services": {f"s{n}": {"image": f"{r}:{t}@sha256:" + "a" * 64} for n, (r, t) in enumerate(images.items())}
        }
        for rel, doc in files.items():
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text(yaml.safe_dump(doc), encoding="utf-8")

    # Each row: the keys that must be blamed, and no others.
    agent_cases: list[tuple[str, set[str], dict, dict]] = [("every agent level with its server passes", set(), {}, {})]
    for _, key, repo, older, newer in expected:
        agent_cases += [
            (f"{key} older than its server passes", set(), {key: older}, {}),
            # .10 sorts before .9 as text, so this is also the numeric case.
            (f"{key} newer than its server fails", {key}, {key: newer}, {}),
            (f"{key} absent fails", {key}, {key: None}, {}),
        ]
        agent_cases += [
            (f"{key} at {bad!r} is not a version", {key}, {key: bad}, {})
            for bad in (
                "latest",
                tags[repo] + ".",
                "v" + tags[repo],
                tags[repo] + "-rc1",
                tags[repo].rpartition(".")[0],
            )
        ]
    for repo, tag in tags.items():
        reporting = {key for _, key, r, _, _ in expected if r == repo}
        agent_cases += [
            (f"no {repo} to compare with fails", reporting, {}, {repo: None}),
            (f"a prerelease {repo} is not its release", reporting, {}, {repo: f"{tag}-rc1"}),
        ]
    for name, blamed, pins, servers in agent_cases:
        with tempfile.TemporaryDirectory() as tmp:
            agent_tree(pathlib.Path(tmp), pins, servers)
            found = agent_problems(pathlib.Path(tmp))
        ok = sorted(p.split()[1] for p in found) == sorted(blamed)
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {found})"))
    for gone in (linux, role):
        with tempfile.TemporaryDirectory() as tmp:
            agent_tree(pathlib.Path(tmp), {}, {})
            (pathlib.Path(tmp) / gone).unlink()
            found = agent_problems(pathlib.Path(tmp))
        ok = sorted(p.split()[1] for p in found) == sorted(key for rel, key, *_ in expected if rel == gone)
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {gone} missing fails" + ("" if ok else f" (got {found})"))
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main())
