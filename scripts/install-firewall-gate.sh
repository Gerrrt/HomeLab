#!/usr/bin/env bash
#
# Install, or check, the forced command for prometheus's job key on morpheus
# (scripts/firewall-gate.sh, ADR-0150).
#
# INSTALL needs a login that is NOT the job key: that key runs only the gate,
# so it cannot replace it, and that is the point. Run it from a Hicks
# workstation whose key is on `admin` under System → User Manager. `admin`'s
# login shell is the console menu, which hands `-c` to /bin/sh, so a command
# runs as it would for root.
#
# CHECK runs with the job key, from prometheus, and asks the installed gate for
# its own sha256 with the verb `version`. A gate older than the repository's
# answers with a different hash, or refuses the verbs a newer collector sends,
# and either way the collector's job fails and ScheduledJobFailed says so.
# --check says which.
#
# Usage: scripts/install-firewall-gate.sh [--target USER@HOST]
#        scripts/install-firewall-gate.sh --check [--target USER@HOST]
#
#   --target   default admin@10.0.99.1 to install, root@10.0.99.1 to check
set -euo pipefail

GATE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/firewall-gate.sh"
REMOTE=/root/bin/homelab-gate
MODE=install
TARGET=""

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
ok()  { printf '\033[0;32m%s\033[0m\n' "$*"; }

while (($#)); do
  case "$1" in
    --check)  MODE=check; shift ;;
    --target) [[ -n "${2:-}" ]] || die "--target needs a value"; TARGET="$2"; shift 2 ;;
    *) die "unknown argument $1" ;;
  esac
done
[[ -r "$GATE" ]] || die "cannot read $GATE"
grep -q $'\r' "$GATE" && die "$GATE has CR line endings; FreeBSD's sh would refuse it"
want="$(sha256sum "$GATE" | cut -d' ' -f1)"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)

if [[ $MODE == check ]]; then
  TARGET="${TARGET:-root@10.0.99.1}"
  got="$("${SSH[@]}" "$TARGET" version </dev/null)" \
    || die "the gate on $TARGET did not answer \`version\`: not installed, or this key is not the job key"
  [[ "$got" == "$want" ]] \
    || die "the gate on $TARGET is $got, the repository's is $want — run this without --check from a Hicks workstation"
  ok "the gate on $TARGET matches the repository ($want)"
  exit 0
fi

TARGET="${TARGET:-admin@10.0.99.1}"
# Written to a temporary name and moved, so a dropped connection never leaves
# a half-written gate that every job would then run. 0500: root reads and runs
# it, and nothing else on the firewall writes it.
"${SSH[@]}" "$TARGET" \
  "mkdir -p /root/bin && chmod 0700 /root/bin && cat > $REMOTE.new && chmod 0500 $REMOTE.new && mv -f $REMOTE.new $REMOTE" \
  < "$GATE" || die "could not write $REMOTE on $TARGET"
got="$("${SSH[@]}" "$TARGET" "sha256 -q $REMOTE" </dev/null)" || die "could not read back $REMOTE"
[[ "$got" == "$want" ]] || die "$REMOTE on $TARGET is $got after the copy, expected $want"
ok "installed $REMOTE on $TARGET ($want)"
