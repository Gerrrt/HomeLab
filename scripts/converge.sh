#!/usr/bin/env bash
#
# Bring the deployment checkout to what `main` says, and record what is
# deployed (#99).
#
#   scripts/converge.sh [--stack observability|sensitive|media] [--dry-run]
#                       [--allow-unsigned] [--allow-red] [--unfreeze]
#                       [--freeze REASON] [--release] [--self-test]
#
# WHY THIS EXISTS
#
# Deployment was `make up` typed into an SSH session, which has three problems
# and only the first one is obvious.
#
#   1. Nothing recorded what was deployed. `make up` on an uncommitted working
#      tree and `make up` on `main` produce the same output and the same exit
#      code, and the difference surfaces weeks later as a config nobody can
#      account for. `oracle` is the worked example — scripts/deploy-agent.sh's
#      header is four paragraphs of one host quietly running something other
#      than what the repository said, for two days, because nothing compared
#      the two.
#
#   2. Nothing detected drift. A config edited on the host stayed edited until
#      the next deploy overwrote it silently, so the edit was lost AND never
#      seen.
#
#   3. It is the "nothing schedules anything" problem (#77) wearing a different
#      hat, and #77 already built the answer: a timer, a wrapper that records
#      the outcome, and alert rules that read the record. This reuses all
#      three rather than introducing a second way to run things on a schedule.
#
# WHAT CONVERGENCE MEANS HERE, EXACTLY
#
# Fetch `main` from the canonical URL, refuse to move unless the tip carries a
# good signature from the pinned key, fast-forward, and run `make up`. That is
# the whole loop. It deliberately does NOT reimplement deployment: `make up` is
# still what renders the config and starts the stack, so every runbook that
# says `make up` stays true and this script's blast radius is the DECISION to
# deploy, not the deployment.
#
# The no-op path costs one fetch and one look at the stack's containers. When
# the checkout is already at the fetched tip, the tree is clean and `make up`
# last applied that same revision, nothing is rendered and no running container
# is touched — which is what makes an hourly cadence reasonable. The one thing
# it does is start a service that should be running and is not (ADR-0087,
# "Stopped services" below).
#
# "AT THE TIP" IS NOT "DEPLOYED", and the first version treated it as though it
# were. On 2026-10-01 the checkout reached #781's merge by a `git pull` by hand,
# with no `make up`. This script then compared HEAD with `main`, found them
# equal and recorded "converged", behind=0, hourly, while Prometheus served the
# pre-merge rules — every deploy alert reads HEAD, so none could see it. `make
# up` now ends by recording the revision it applied (scripts/record-applied.sh),
# and HEAD is compared with that too: a checkout that moved without a deploy is
# deployed on the next run, and homelab_deploy_unapplied says so until it is.
#
# WHY IT FETCHES A URL AND NOT `origin`
#
# `origin` is git@github.com:Gerrrt/HomeLab.git — SSH, with a key that can also
# push. A systemd unit has no ssh-agent, so that path would need a
# passphraseless key readable by an unattended process, and that key would
# carry write access to the repository this host executes.
#
# The repository is public, so the agent needs no credential at all. It fetches
# an explicit https:// URL, which cannot push and cannot be redirected by a
# rewritten `remote.origin.url` in a checkout someone has already edited. The
# URL is pinned below and asserted against `origin` only as a sanity check, not
# trusted from it.
#
# WHY THE SIGNATURE GATE, AND WHAT IT DOES NOT BUY
#
# A host that executes whatever a branch says, unattended, has moved the
# question from "do I trust this code" to "do I trust whoever can move that
# branch". The gate narrows it back: every commit is checked against ONE
# fingerprint pinned in this file, and `main` only moves if the tip verifies.
#
# That is not a guess about how this repository works, it is a measured
# property of it. Every one of the last 110 first-parent commits on `main` —
# unbroken back to PR #33 on 2026-08-19, which is the history purge and the
# last time anything reached `main` other than through a pull request — is a
# merge commit GitHub made and signed. All 110 verify against the fingerprint
# below, with `%G?` of `U` and `%GF` equal to the pin.
#
# So the gate costs nothing today and refuses two things it should refuse: a
# commit pushed straight to `main` past the pull request, and a tip served by
# anything that is not GitHub.
#
# It does NOT stop a compromised GitHub account. An attacker who can open and
# merge a pull request gets a signature like anyone else, and this host would
# deploy it within the hour. That risk is real, it is not new — the operator
# ran `make up` from this checkout after pulling, which executed the same code
# — and what this change alters is the window: from "whenever someone next
# deploys" to "at most an hour", with no human glancing at the diff. The
# compensating controls are the record, not the gate, and since ADR-0207 the
# hold: code waits four hours and the owner is paged before it runs ("CODE
# WAITS FOUR HOURS" below). Every convergence writes the revision it deployed,
# and DeployBehind / DeployUnverified / DeployDrifted in
# prometheus/rules/deploy.rules.yaml make an unexpected one visible.
#
# WHY A DIRTY TREE IS A HARD STOP
#
# Refusing is the point. Overwriting is what the old model did, and losing the
# edit while never reporting it is problem 2 above. So an uncommitted change in
# the deployment checkout stops the run, exits non-zero, and shows up as
# ScheduledJobFailed and DeployDrifted — loudly, every hour, until a human
# either commits it or throws it away. There is no --force. `git checkout -- .`
# is one command and it is the human's to type.
#
# Usage:
#   scripts/converge.sh                    fetch, verify, fast-forward, make up
#   scripts/converge.sh --dry-run          say what it would do, change nothing
#   scripts/converge.sh --allow-unsigned   fast-forward past a failed signature
#   scripts/converge.sh --allow-red        deploy a tip whose CI did not pass (#833)
#   scripts/converge.sh --unfreeze         clear a failed deploy's freeze, then
#                                          converge (ADR-0164; make converge-unfreeze)
#   scripts/converge.sh --freeze REASON    freeze the stack by hand: report-only
#                                          until --unfreeze (make converge-freeze)
#   scripts/converge.sh --release          release the held code up to main's tip
#                                          now, then converge (ADR-0207;
#                                          make converge-release)
#   scripts/converge.sh --self-test        run the fixtures: the CI gate, then
#                                          every refusal against a throwaway
#                                          repository and key (#854)
#   scripts/converge.sh --stack sensitive  converge trinity's tier, not the
#                                          monitoring host's (default observability)
#   scripts/converge.sh --stack media      converge smaug's stack, as root, from
#                                          scripts/smaug-converge.sh (ADR-0148)
#
# A FAILED DEPLOY FREEZES THE STACK (ADR-0164). When `make up` fails, the run
# keeps a freeze record beside the hold file, at
# `git rev-parse --git-path homelab-freeze-<stack>`: the revision, the time,
# the reason and the path of the deploy's output, homelab-freeze-<stack>.log.
# It is written before the deploy and removed only when the deploy exits 0, so
# a run killed part way leaves it too. While it exists every run is report-only. It fetches,
# verifies and records, honours the hold file and starts stopped services, and
# applies nothing, so an hourly timer, or a CI kick, does not restart the
# stack into the same failure again and again. homelab_deploy_frozen says so,
# and DeployFrozen fires. A fix merged to main does not deploy by itself: a
# person reads the record and runs `make converge-unfreeze STACK=<stack>`,
# which removes it and converges once. There is no automatic rollback: an
# image bump can run a one-way migration, and going back is a person's call.
#
# CODE WAITS FOUR HOURS BEFORE IT RUNS (ADR-0207). The signature proves a
# commit came through a GitHub merge, and CI proves it passed; neither proves
# the person who owns the account merged it. A commit whose own change touches
# any path make up reads (anything outside SKIP_PATHS_RE below) is held for
# HOMELAB_CONVERGE_HOLD_MINUTES from the first run that saw it, kept in
# `git rev-parse --git-path homelab-seen-<stack>`. While one is held,
# homelab_deploy_code_hold is 1 and DeployCodeHeld pages the owner's phone.
# The host deploys everything below the first held commit, so a docs-only
# merge still lands in minutes unless held code sits in front of it. Two ways
# out, both only from a shell on the host, which a GitHub account does not
# give: `make converge-release STACK=<stack>` releases everything up to main's
# tip as it is fetched then, and `make converge-freeze STACK=<stack>
# REASON=...` stops the host applying anything until a person unfreezes it.
#
# Environment:
#   TEXTFILE_DIR             where homelab-deploy.prom goes
#                            (default /var/lib/node_exporter/textfile_collector)
#   HOMELAB_CONVERGE_APPLY   0 makes every run report-only, as though --dry-run
#                            had been passed. Set in /etc/default/homelab-timers
#                            to watch the agent decide for a while before
#                            letting it act. Recorded as
#                            homelab_deploy_apply_enabled, so the mode is
#                            visible from Prometheus rather than only from a
#                            file on the host.
#   HOMELAB_CONVERGE_QUIET   HH:MM-HH:MM, local time, may wrap midnight. A run
#                            inside the window that would run `make up` leaves
#                            the checkout where it is and exits 0; the first run
#                            after it catches up. Unset: no window. Recorded as
#                            homelab_deploy_deferred, which DeployBehind reads,
#                            so a night of waiting does not page.
#   HOMELAB_CONVERGE_HOLD_MINUTES  how long a commit that changes what make up
#                            reads waits, from the first run that saw it, before
#                            this host applies it (ADR-0207). Default 240; 0
#                            turns the hold off. A held commit is recorded as
#                            homelab_deploy_code_hold, which pages; the setting
#                            itself as homelab_deploy_hold_minutes, so a hold
#                            turned off raises DeployHoldOff.
#   HOMELAB_CONVERGE_WALK    how many commits below the tip the CI walk asks
#                            about before it stops (default 10).
#   HOMELAB_CONVERGE_LOCK_WAIT  seconds to wait for another deploy's lock before
#                            leaving it alone and exiting 0 (default 600).
#   HOMELAB_CONVERGE_REVIVE_GRACE  seconds a stopped service is left alone
#                            before it is started again (default 1800).
#   CONVERGE_EPOCH           the self-test's clock for the hold, in seconds,
#                            and CONVERGE_NOW (HH:MM) its clock for the quiet
#                            window. Honoured only with CONVERGE_UNSAFE_SELF_TEST.
#   CONVERGE_GITHUB_TOKEN    optional. A fine-grained token with no permissions,
#                            as GLANCE_GITHUB_TOKEN is: it raises the CI ask from
#                            60 an hour per address, shared with every other
#                            anonymous caller in the house, to 5,000. It reads
#                            public data only and cannot push. Passed to curl on
#                            stdin, never on its command line.
#   CONVERGE_UNSAFE_SELF_TEST  the self-test's, and nobody else's. When set,
#                            CONVERGE_DEPLOY_ROOT, CONVERGE_FETCH_URL and
#                            CONVERGE_SIGNING_FPR replace the deployment root,
#                            the URL fetched and the pinned fingerprint, and
#                            CONVERGE_EPOCH and CONVERGE_NOW the clocks, so the
#                            fixtures can run every refusal below against a
#                            throwaway repository and a throwaway key (#854).
#                            Unset, all five are ignored. Set on a host, it is
#                            a host told to trust another key, and says so.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Read-only, credential-free, and not taken from the checkout's own config.
CANONICAL_URL="https://github.com/Gerrrt/HomeLab.git"
# What the fetch names. The canonical URL everywhere but the self-test, which
# serves `main` from a bare repository it built (CONVERGE_UNSAFE_SELF_TEST).
FETCH_URL="${CANONICAL_URL}"
BRANCH="main"

# GitHub's web-flow signing key, full fingerprint. Not the 16-hex key id: a key
# id is claimed by the signature itself and a fingerprint is not. The `%GF`
# placeholder is empty unless gpg actually verified, so comparing it to this is
# one comparison that asserts both "verified" and "by the right key".
#
# GitHub's published key file also carries 4AEE18F83AFDEB23, which EXPIRED on
# 2024-01-16 and is not this. Importing the file gets both; only this one is
# accepted.
SIGNING_FPR="968479A1AFF927E37D1A566BB5690EEEBB952194"

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/homelab-deploy.prom"

die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn() { printf '\033[0;33mwarning:\033[0m %s\n' "$*" >&2; }
green(){ printf '\033[0;32m%s\033[0m\n' "$*"; }

usage() { sed -n '/^# Usage:/,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# ---------------------------------------------------------------------------
# CI: did the tip pass before it is deployed? (#833)
# ---------------------------------------------------------------------------
#
# The signature proves a commit came through a GitHub merge. It does not prove
# the merge was green: until #833 the ruleset required no status checks, so a
# pull request with a failing Lint could be merged, signed, and deployed here
# within the hour. The ruleset now requires them (.github/rulesets/main.json),
# and this asks again on the host, so the gate does not live only in a GitHub
# setting that a later edit can loosen without a diff anyone reviews.
#
# What is asked is the merge commit's OWN push run, not the pull request's:
# the commit being deployed is the one that has to have passed.
#
# The four required ci.yml jobs that run on a push to main. "No
# close keyword in prose" is required by the ruleset but runs on pull_request
# only, so a merge commit never carries it and requiring it here would hold
# every deploy forever.
# scripts/check-ruleset.sh asserts this list sits inside the ruleset's.
REQUIRED_CHECKS=("Lint" "Validate configs" "Boot hardened services" "Secret scan")

# Read-only, and anonymous unless CONVERGE_GITHUB_TOKEN is set. 60 requests an
# hour per address is the anonymous limit, and the three converging hosts
# (prometheus, trinity, smaug) and Glance share the house's one address
# (#1796); this asks once per run, and only on runs that have something to
# deploy. With a token the limit is the token's own 5,000. The token is a
# no-permission fine-grained one: it reads what anybody can read, so it adds
# no authority to this host, and it reaches curl through --config on stdin
# so that `ps` on the host never shows it.
ci_fetch() {
  local url="https://api.github.com/repos/Gerrrt/HomeLab/commits/$1/check-runs?per_page=100&filter=latest"
  if [[ -n "${CONVERGE_GITHUB_TOKEN:-}" ]]; then
    printf 'header = "Authorization: Bearer %s"\n' "${CONVERGE_GITHUB_TOKEN}" \
      | curl -fsS --max-time 20 --config - -H 'Accept: application/vnd.github+json' "${url}"
  else
    curl -fsS --max-time 20 -H 'Accept: application/vnd.github+json' "${url}"
  fi
}

# check-runs JSON on stdin -> one line per required check:
#   <name> TAB <status> TAB <conclusion>
# status is GitHub's (queued, in_progress, completed) or `missing` when no run of
# that name exists; conclusion is GitHub's (success, failure, cancelled,
# timed_out, ...) or `-` until completed. Only runs posted by GitHub Actions
# count: on a public repository another installed app could post a check named
# "Lint", and the ruleset pins integration_id for the same reason.
ci_summarise() {
  python3 -c '
import json, sys
required = sys.argv[1:]
runs = json.load(sys.stdin).get("check_runs", [])
latest = {}
for r in runs:
    if (r.get("app") or {}).get("slug") != "github-actions":
        continue
    name = r.get("name")
    if name in required and (name not in latest or r.get("id", 0) > latest[name].get("id", 0)):
        latest[name] = r
for name in required:
    r = latest.get(name)
    if r is None:
        print("\t".join([name, "missing", "-"]))
    else:
        print("\t".join([name, r.get("status") or "-", r.get("conclusion") or "-"]))
' "${REQUIRED_CHECKS[@]}"
}

# Decide what the summary means. Prints exactly one word: green, wait or red.
#
#   $1  seconds since the tip was committed. Passed for the record and a
#       future policy; the one below deliberately does not use it
#   $2  1 if the API answered, 0 if curl or the JSON parse failed
#   stdin  the lines ci_summarise printed (nothing at all when $2 is 0)
#
# What each word does to the run:
#   green  deploy it
#   wait   leave the host where it is and exit 0; the next hourly run asks again,
#          and DeployBehind fires if waiting lasts 3h
#   red    refuse, exit non-zero (ScheduledJobFailed, DeployTipRed), unless
#          --allow-red was passed
#
# The policy (#833): only a check that FINISHED and FAILED is red. Everything
# that is merely not-yet-known waits, and a wait that never ends is DeployBehind
# at 3h, not a silent deploy:
#
#   missing     wait. A fresh merge may not have started CI; a renamed job never
#               will, and holding the host until a human looks is the safe half
#               of that ambiguity. The commit's age is not used for that reason.
#   cancelled   wait. ci.yml cancels a run when the next push lands, so a
#               cancellation is usually "superseded", not "failed". So is stale.
#   API down    wait. Proceeding would mean an unreachable GitHub disables the
#               gate; staying keeps the host on configuration that did pass.
#
# A red anywhere wins over a wait elsewhere: a failure is final, and waiting on
# the other checks would only delay saying so. neutral and skipped pass, as they
# do for the ruleset's required checks.
ci_verdict() {
  local api_ok="$2" name status conclusion red=0 wait=0 seen=0
  # Drain stdin on every path, so the writer never dies of a broken pipe.
  #
  # `|| [[ -n ${name} ]]` reads a last line with no newline, and the caller
  # below sends exactly that: ci_summary is a $(...), which strips the newline,
  # and printf '%s' does not put it back. Without it the LAST required check —
  # Secret scan — was never looked at, so a tip with Secret scan failed or still
  # running deployed as green. The unit fixtures above piped ci_summarise
  # straight in, newline intact, and could not see it; the end-to-end one in
  # self_test_converge did (#854).
  while IFS=$'\t' read -r name status conclusion || [[ -n "${name}" ]]; do
    [[ -n "${name}" ]] || continue
    seen=$((seen + 1))
    if [[ "${status}" != "completed" ]]; then
      wait=1                                    # queued, in_progress, missing
    else
      case "${conclusion}" in
        success|neutral|skipped) ;;
        cancelled|stale)         wait=1 ;;
        *)                       red=1 ;;       # failure, timed_out, action_required, ...
      esac
    fi
  done
  if ((red)); then echo red
  elif ((api_ok == 0 || seen == 0 || wait)); then echo wait
  else echo green
  fi
}

# The newest commit behind a tip that is still in CI that CAN be deployed
# (#1026). Prints its full sha and returns 0, or returns 1 having found none.
#
# Why this exists. The gate above asks about the tip and only the tip. On a busy
# main, a new tip usually lands before the previous one's CI finishes, so every
# hourly run found an unfinished tip and stayed put: on 2026-10-07 trinity sat
# on one revision from 12:29 to past 15:00, 23 commits behind, while e4cf127 —
# a newer commit than the deployed one — had already passed. "Wait" was the
# right answer about the tip and the wrong answer about the host.
#
# What it walks. main's first-parent history from just below the tip down to
# HEAD, newest first. Each first-parent commit is a merge, and its own push run
# is the run #833 asks about — the same question, asked one commit further back.
# A candidate must, in this order:
#   - be a fast-forward from HEAD (on a linear main every one is);
#   - carry a good signature from the pinned key (verify_commit), because it is
#     the commit being deployed. --allow-unsigned does not reach this far: it is
#     a decision about one commit a human looked at, not a policy for a walk;
#   - be green by ci_verdict. A red one is skipped, not fatal: a newer green
#     commit contains its changes, and its own run is what says whether the
#     result passed. Only a red TIP is fatal, as before. A wait one is skipped.
#
# HEAD is a candidate too, last, when it is unapplied ($3 is 1): the fallback
# that moved the checkout and whose make up failed is re-applied, as a failed
# deploy of the tip always was.
#
# What stops it. WALK_CAP candidates (HOMELAB_CONVERGE_WALK, default 10), because
# ci_fetch is anonymous: 60 requests an hour per address, and all three
# converging hosts leave through the same WAN address. And an API failure: the
# likeliest cause is that limit, and asking again only spends more of it — so
# it stops and the host stays where it is, exactly as a failed ask about the
# tip does.
ci_newest_green() {
  local tip="$1" cap="$2" with_head="$3" cand short summary ok verdict looked=0
  while read -r cand; do
    [[ -n "${cand}" ]] || continue
    # Every commit looked at counts, skipped or asked about, so the cap bounds
    # how far back the walk goes and not only how often it asks.
    if ((looked >= cap)); then
      warn "looked at ${cap} commit(s) below the tip without finding one that passed — HOMELAB_CONVERGE_WALK caps the walk"
      return 1
    fi
    looked=$((looked + 1))
    short="$(git rev-parse --short=12 "${cand}")"
    git merge-base --is-ancestor HEAD "${cand}" || { warn "  ${short}: not a fast-forward from HEAD — skipped"; continue; }
    verify_commit "${cand}" || { warn "  ${short}: did not verify against the pinned key — skipped"; continue; }
    if summary="$(ci_fetch "${cand}" | ci_summarise 2>/dev/null)" && [[ -n "${summary}" ]]; then
      ok=1
    else
      warn "  ${short}: could not ask CI — stopping the walk, rather than spending more of the API limit"
      return 1
    fi
    verdict="$(printf '%s' "${summary}" | ci_verdict 0 "${ok}")"
    case "${verdict}" in
      green) printf '%s\n' "${cand}"; return 0 ;;
      red)   warn "  ${short}: CI did not pass — skipped; a newer commit that passes carries its changes" ;;
      *)     warn "  ${short}: CI has not finished either — skipped" ;;
    esac
  done < <(git rev-list --first-parent "HEAD..${tip}" | tail -n +2
           # HEAD itself, last, when make up has not applied it: a fallback whose
           # make up failed. Without this the walk starts above HEAD, finds
           # nothing newer green, and the failed deploy is never retried.
           ((with_head)) && git rev-parse HEAD)
  return 1
}

# Fixtures for the three functions above: the parse against check-runs shaped
# like GitHub's, and the verdict against each state a tip can be in. Then the
# whole script, end to end, by self_test_converge below (#854).
self_test() {
  local fail=0 got
  check() {
    if [[ "$2" == "$3" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$1" "$2" "$3"; fail=1; fi
  }
  # One check-run. $1 name, $2 status, $3 conclusion (null for none), $4 app, $5 id.
  run() { printf '{"id":%s,"name":"%s","status":"%s","conclusion":%s,"app":{"slug":"%s"}}' "$5" "$1" "$2" "$3" "$4"; }
  runs() { local IFS=,; printf '{"total_count":%s,"check_runs":[%s]}' "$#" "$*"; }
  # The tip of main on 2026-10-03, as the API returned it, CodeQL included.
  green_tip() {
    runs "$(run 'Analyze (python)' completed '"success"' github-actions 1)" \
         "$(run Lint completed '"success"' github-actions 2)" \
         "$(run 'Validate configs' completed '"success"' github-actions 3)" \
         "$(run 'Boot hardened services' completed '"success"' github-actions 4)" \
         "$(run 'Secret scan' completed '"success"' github-actions 5)"
  }
  verdict() { printf '%s' "$1" | ci_summarise | ci_verdict "$2" 1; }

  got="$(green_tip | ci_summarise | cut -f2,3 | sort -u | tr '\t\n' ': ')"
  check "the four required checks are read, CodeQL is not" "${got}" "completed:success "
  got="$(runs "$(run Lint completed '"success"' some-other-app 9)" | ci_summarise | head -1)"
  check "a 'Lint' from another app is not Actions' Lint" "${got}" "$(printf 'Lint\tmissing\t-')"
  got="$(runs "$(run Lint completed '"failure"' github-actions 1)" "$(run Lint completed '"success"' github-actions 2)" \
         | ci_summarise | head -1)"
  check "a re-run supersedes the run it re-ran" "${got}" "$(printf 'Lint\tcompleted\tsuccess')"
  got="$(runs "$(run Lint in_progress null github-actions 1)" | ci_summarise | head -1)"
  check "a running check has no conclusion yet" "${got}" "$(printf 'Lint\tin_progress\t-')"

  check "all four green is green" "$(verdict "$(green_tip)" 600)" green
  check "one failure is red" \
    "$(verdict "$(green_tip | sed 's/"name":"Lint","status":"completed","conclusion":"success"/"name":"Lint","status":"completed","conclusion":"failure"/')" 600)" red
  check "one still running is wait" \
    "$(verdict "$(green_tip | sed 's/"name":"Secret scan","status":"completed","conclusion":"success"/"name":"Secret scan","status":"in_progress","conclusion":null/')" 120)" wait
  # The policy's three waits, each of which a looser rule would turn into a
  # deploy or a page.
  check "a required check with no run at all is wait, however old the tip" \
    "$(verdict "$(runs "$(run Lint completed '"success"' github-actions 2)")" 86400)" wait
  check "a cancelled check is wait: superseded, not failed" \
    "$(verdict "$(green_tip | sed 's/"name":"Lint","status":"completed","conclusion":"success"/"name":"Lint","status":"completed","conclusion":"cancelled"/')" 600)" wait
  check "an API that did not answer is wait, never green" \
    "$(ci_verdict 600 0 </dev/null)" wait
  check "an answer with no lines is wait, never green" \
    "$(printf '' | ci_verdict 600 1)" wait
  check "timed_out is a failure" \
    "$(verdict "$(green_tip | sed 's/"name":"Lint","status":"completed","conclusion":"success"/"name":"Lint","status":"completed","conclusion":"timed_out"/')" 600)" red
  check "a failure beats a check still running" \
    "$(verdict "$(runs "$(run Lint completed '"failure"' github-actions 1)" "$(run 'Secret scan' in_progress null github-actions 2)")" 600)" red
  # As the main path feeds it: through a $(...) and printf '%s', last newline gone.
  got="$(green_tip | sed 's/"name":"Secret scan","status":"completed","conclusion":"success"/"name":"Secret scan","status":"completed","conclusion":"failure"/' | ci_summarise)"
  check "the last check counts without its newline" "$(printf '%s' "${got}" | ci_verdict 600 1)" red

  self_test_converge
  return "${fail}"
}

# The decisions, end to end (#854). Each refusal is the thing that keeps a bad
# `main` off a host, and until this each one was tested only by never having
# fired. So every one runs here against a real repository, a real signature and
# a real fetch:
#
#   - a throwaway GNUPGHOME holding two ed25519 keys, the "pinned" one and an
#     impostor, so a good signature from the wrong key is a fixture and not an
#     argument;
#   - a bare repository standing in for GitHub, served to the fetch through
#     CONVERGE_FETCH_URL, and a clone of it as the deployment checkout;
#   - a COPY of this script and record-applied.sh committed in that clone and
#     run from it, so REPO_ROOT is derived exactly as on a host and the
#     REPO_ROOT == DEPLOY_ROOT refusal is the real one;
#   - `make` and `curl` stubbed on PATH: make logs that it was asked and writes
#     the applied record as the Makefile's `up` does, curl serves check-runs
#     JSON built by the helpers above;
#   - `docker` stubbed too, serving the containers a case lists and logging what
#     it was asked to start. No case can reach the host's real daemon — every
#     run, not only the stopped-service ones, goes through "Stopped services".
#
# A refusal passes only if it exits 1, says why, AND never reached `make`. That
# last part is the point: delete any one refusal and the run behind it goes on
# to deploy, and its fixture fails.
#
# Runs as a function of the parent self_test, so check() and the JSON builders
# are in scope and a failure lands in the same `fail`.
self_test_converge() {
  local T PIN IMPOSTOR RETIRED OUT RC here
  local name
  for name in git gpg gpgconf python3; do
    if ! command -v "${name}" >/dev/null 2>&1; then
      printf '\033[0;33m  SKIP\033[0m converge end to end: %s is not installed\n' "${name}"
      return 0
    fi
  done

  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  # -P: REPO_ROOT inside the copy is a `pwd`, and a symlinked TMPDIR would
  # otherwise make every run a REPO_ROOT != DEPLOY_ROOT refusal.
  T="$(cd "$(mktemp -d)" && pwd -P)"
  # Cleanup must not change the exit status, and must not leave an agent behind.
  # shellcheck disable=SC2064,SC2154  # T is fixed now and is what must be removed; rc is the trap's own
  trap "rc=\$?; GNUPGHOME='${T}/gnupg' gpgconf --kill all >/dev/null 2>&1 || :; GNUPGHOME='${T}/gnupg' gpgconf --remove-socketdir >/dev/null 2>&1 || :; rm -rf '${T}'; exit \"\${rc}\"" EXIT INT TERM

  # Nothing from the operator's own git or gpg reaches the fixture: a global
  # commit.gpgsign would sign the "unsigned" tip, and their keyring would be the
  # one asked.
  export GNUPGHOME="${T}/gnupg" GIT_CONFIG_GLOBAL="${T}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  mkdir -m 0700 "${GNUPGHOME}"
  git config --file "${GIT_CONFIG_GLOBAL}" user.name "converge self-test"
  git config --file "${GIT_CONFIG_GLOBAL}" user.email "selftest@converge.invalid"
  git config --file "${GIT_CONFIG_GLOBAL}" init.defaultBranch main
  gpg --batch --quiet --passphrase '' --quick-gen-key 'pinned <pinned@converge.invalid>' ed25519 sign never 2>/dev/null
  gpg --batch --quiet --passphrase '' --quick-gen-key 'impostor <impostor@converge.invalid>' ed25519 sign never 2>/dev/null
  gpg --batch --quiet --passphrase '' --quick-gen-key 'retired <retired@converge.invalid>' ed25519 sign never 2>/dev/null
  # Now, quietly, rather than chattering on the first signature.
  gpg --batch --check-trustdb >/dev/null 2>&1 || :
  fpr_of() { gpg --batch --with-colons --list-secret-keys "$1" | awk -F: '$1 == "fpr" { print $10; exit }'; }
  PIN="$(fpr_of pinned@converge.invalid)"
  IMPOSTOR="$(fpr_of impostor@converge.invalid)"
  RETIRED="$(fpr_of retired@converge.invalid)"

  mkdir "${T}/bin" "${T}/prom"
  # For everything below, not only the converge runs: fresh() calls
  # record-applied.sh itself, and without this it wrote its fixture's revision
  # to this host's real homelab-applied-observability.prom.
  export TEXTFILE_DIR="${T}/prom"
  cat > "${T}/bin/make" <<EOF
#!/usr/bin/env bash
# The Makefile's up target, as far as converge can tell: it ran, and it ended by
# recording what it applied (Makefile, scripts/record-applied.sh).
set -euo pipefail
printf '%s\n' "\$*" >> '${T}/make.log'
# A deploy that fails, for the case that has to retry one.
[[ -e '${T}/make-fails' ]] && { echo 'make stub: up failed' >&2; exit 1; }
# One that never finishes, for the run a timeout kills part way.
[[ -e '${T}/make-hangs' ]] && sleep 4
for a in "\$@"; do [[ "\${a}" == STACK=* ]] && ./scripts/record-applied.sh "\${a#STACK=}"; done
exit 0
EOF
  # check-runs for the commit asked about: ci/<sha>.json when a case wrote one,
  # ci.json otherwise; ci/<sha>.fail makes that commit's ask fail as curl -f
  # does. Every ask is logged, so a case can count them.
  cat > "${T}/bin/curl" <<EOF
#!/bin/sh
sha=""
for a in "\$@"; do
  case "\$a" in */commits/*/check-runs*) sha="\${a#*/commits/}"; sha="\${sha%%/*}" ;; esac
done
printf '%s\n' "\$sha" >> '${T}/curl.log'
printf '%s\n' "\$*" >> '${T}/curl-args.log'
[ -n "\${CURL_STDIN_LOG:-}" ] && cat >> "\${CURL_STDIN_LOG}"
[ -n "\$sha" ] && [ -e '${T}/ci/'"\$sha"'.fail' ] && exit 22
if [ -n "\$sha" ] && [ -f '${T}/ci/'"\$sha"'.json' ]; then cat '${T}/ci/'"\$sha"'.json'; else cat '${T}/ci.json'; fi
EOF
  # Containers as `id|name|status|policy|finished|service|working_dir|oneoff`.
  # `ps` answers only for the working directory it was asked about, so a
  # scratch project's container in the list proves the selector.
  cat > "${T}/bin/docker" <<'EOF'
#!/usr/bin/env bash
F="${DOCKER_FIXTURE_DIR:?}"
case "$1" in
  info)    [[ -e "${F}/docker-down" ]] && exit 1; exit 0 ;;
  # The services compose counts as active: the case's own list, or every
  # service it put in the containers file.
  compose) [[ -e "${F}/compose-fails" ]] && exit 1
           if [[ -f "${F}/services" ]]; then cat "${F}/services"
           elif [[ -f "${F}/containers" ]]; then cut -d'|' -f6 "${F}/containers"; fi ;;
  ps)      [[ -e "${F}/ps-fails" ]] && exit 1
           wd=""
           for a in "$@"; do
             [[ "${a}" == label=com.docker.compose.project.working_dir=* ]] && wd="${a#*working_dir=}"
           done
           [[ -f "${F}/containers" ]] || exit 0
           awk -F'|' -v wd="${wd}" '$7 == wd && $8 == "False" { print $1 }' "${F}/containers" ;;
  inspect) [[ -e "${F}/inspect-fails" ]] && exit 1
           shift 3
           for id in "$@"; do
             awk -F'|' -v id="${id}" '$1 == id { print "/" $2 "|" $3 "|" $4 "|" $5 "|" $6 }' "${F}/containers"
           done ;;
  # Logs the name, and whether the backup lock was held while it started.
  start)   lock="${F}/deploy/backups/volumes/.lock"
           if [[ -f "${lock}" ]] && ! flock -n "${lock}" true; then
             printf '%s\n' "$2" >> "${F}/docker.log"
           else
             printf '%s(unlocked)\n' "$2" >> "${F}/docker.log"
           fi ;;
  *)       printf 'docker stub: unexpected %s\n' "$*" >&2; exit 2 ;;
esac
EOF
  chmod +x "${T}/bin/make" "${T}/bin/curl" "${T}/bin/docker"
  # container <name> <status> <policy> <minutes since it stopped> [working dir] [oneoff]
  container() {
    printf '%s|%s|%s|%s|%s|%s|%s|%s\n' "id-$1" "$1" "$2" "$3" \
      "$(date -u -d "-$4 minutes" +%Y-%m-%dT%H:%M:%S.000000000Z)" "$1" \
      "${5:-${T}/deploy/stacks/observability}" "${6:-False}" >> "${T}/containers"
  }

  # commit <repo> <unsigned|pinned|impostor> <message>
  commit() {
    case "$2" in
      unsigned) git -C "$1" commit -q --allow-empty --no-gpg-sign -m "$3" ;;
      pinned)   git -C "$1" commit -q --allow-empty -S"${PIN}" -m "$3" ;;
      impostor) git -C "$1" commit -q --allow-empty -S"${IMPOSTOR}" -m "$3" ;;
      retired)  git -C "$1" commit -q --allow-empty -S"${RETIRED}" -m "$3" ;;
    esac
  }
  # A fresh world for each case: GitHub at one signed commit, the deployment
  # checkout cloned from it and deployed (its applied record is HEAD), CI green.
  fresh() {
    rm -rf "${T}/work" "${T}/origin.git" "${T}/deploy" "${T}/make.log" "${T}/prom/"* \
           "${T}/containers" "${T}/docker.log" "${T}/docker-down" "${T}/services" \
           "${T}/compose-fails" "${T}/ps-fails" "${T}/inspect-fails" "${T}/ci" "${T}/curl.log" "${T}/make-fails" \
           "${T}/curl-args.log" "${T}/curl-stdin.log" "${T}/make-hangs"
    mkdir "${T}/ci"
    git init -q "${T}/work"
    mkdir "${T}/work/scripts"
    cp "${here}/converge.sh" "${here}/record-applied.sh" "${here}/deploy-lock.sh" "${T}/work/scripts/"
    # smaug's stand-in for `make up`, stubbed as make is: it ran, and it ended
    # by recording what it applied (scripts/smaug-up.sh, ADR-0148).
    cat > "${T}/work/scripts/smaug-up.sh" <<STUB
#!/usr/bin/env bash
set -euo pipefail
printf 'smaug-up\n' >> '${T}/make.log'
./scripts/record-applied.sh media
STUB
    chmod +x "${T}/work/scripts/smaug-up.sh"
    printf 'fixture\n' > "${T}/work/README"
    # As the repository's own .gitignore has it: the backup lock lives there.
    printf 'backups/\n' > "${T}/work/.gitignore"
    git -C "${T}/work" add -A
    commit "${T}/work" pinned "root"
    git clone -q --bare "${T}/work" "${T}/origin.git"
    git clone -q "${T}/origin.git" "${T}/deploy"
    # As on a host, so the "origin is not canonical" warning is not noise here.
    git -C "${T}/deploy" remote set-url origin "${CANONICAL_URL}"
    (cd "${T}/deploy" && ./scripts/record-applied.sh observability)
    green_tip > "${T}/ci.json"
  }
  # GitHub's main moves by one commit, signed as $1.
  advance() {
    commit "${T}/work" "$1" "advance ($1)"
    git -C "${T}/work" push -q "${T}/origin.git" HEAD:main
  }
  # GitHub's main moves by one commit that changes the files named, signed.
  advance_files() {
    local f
    for f in "$@"; do
      mkdir -p "$(dirname "${T}/work/${f}")"
      printf '%s\n' "${RANDOM}" >> "${T}/work/${f}"
      git -C "${T}/work" add -- "${f}"
    done
    git -C "${T}/work" commit -q -S"${PIN}" -m "advance ($*)"
    git -C "${T}/work" push -q "${T}/origin.git" HEAD:main
  }
  converge() {  # <args...> -> OUT, RC
    : > "${T}/make.log"
    : > "${T}/docker.log"
    set +e
    OUT="$(cd "${T}/deploy" && PATH="${T}/bin:${PATH}" CONVERGE_UNSAFE_SELF_TEST=1 DOCKER_FIXTURE_DIR="${T}" \
           CONVERGE_DEPLOY_ROOT="${DEPLOY_FOR_TEST:-${T}/deploy}" \
           CONVERGE_FETCH_URL="${FETCH_FOR_TEST:-${T}/origin.git}" CONVERGE_SIGNING_FPR="${PIN_FOR_TEST:-${PIN}}" \
           HOMELAB_CONVERGE_HOLD_MINUTES="${HOLD_FOR_TEST:-0}" CONVERGE_EPOCH="${EPOCH_FOR_TEST:-}" \
           TEXTFILE_DIR="${T}/prom" ${WRAP:-} ./scripts/converge.sh "$@" 2>&1)"
    RC=$?
    set -e
  }
  # expect <name> <rc> <output substring> <made: 0 never reached make, 1 did>
  expect() {
    local made=0
    [[ -s "${T}/make.log" ]] && made=1
    if [[ "${RC}" == "$2" && "${OUT}" == *"$3"* && "${made}" == "$4" ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else
      printf '\033[0;31m  FAIL\033[0m %s\n       exit %s, wanted %s; make reached %s, wanted %s; wanted output containing: %s\n' \
        "$1" "${RC}" "$2" "${made}" "$4" "$3"
      printf '%s\n' "${OUT}" | sed 's/^/       | /'
      fail=1
    fi
  }
  prom() { awk -v m="homelab_deploy_$1" '$1 == m { print $2 }' "${T}/prom/homelab-deploy.prom" 2>/dev/null; }
  # The freeze record's path (ADR-0164).
  freeze_file() { (cd "${T}/deploy" && git rev-parse --path-format=absolute --git-path homelab-freeze-observability); }
  head_of() { git -C "$1" rev-parse HEAD; }

  fresh
  check "the fixture's deploy record stays in the fixture" \
    "$(ls "${T}/prom")" "homelab-applied-observability.prom"

  # --- the refusals: exit 1, and never reach make -------------------------
  fresh; advance unsigned; converge
  expect "refuses an unsigned tip" 1 "did not verify" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"

  fresh; advance impostor; converge
  expect "refuses a tip signed by a key that is not the pinned one" 1 "did not verify" 0

  # The one fixture where the fingerprint matches and the signature still must
  # not pass: the pinned key, revoked after it signed. %GF is the pin, %G? is R.
  # gpg wrote a revocation certificate at key generation; its armour line is
  # defused with a leading ':' so it cannot be imported by accident.
  fresh; advance retired
  sed 's/^:-----BEGIN/-----BEGIN/' "${GNUPGHOME}/openpgp-revocs.d/${RETIRED}.rev" \
    | gpg --batch --quiet --import 2>/dev/null
  PIN_FOR_TEST="${RETIRED}" converge
  expect "refuses a tip signed by the pinned key once that key is revoked" 1 "did not verify" 0

  fresh; advance pinned; : > "${T}/deploy/stray"; converge
  expect "refuses an untracked file in the checkout" 1 "uncommitted changes" 0
  check "  and records the drift" "$(prom tree_dirty)" 1

  fresh; advance pinned; printf 'edited on the host\n' >> "${T}/deploy/README"; converge
  expect "refuses an edited tracked file" 1 "uncommitted changes" 0

  fresh; commit "${T}/deploy" pinned "a local commit"; advance pinned; converge
  expect "refuses a tip that is not a fast-forward" 1 "is not a fast-forward" 0

  fresh; git -C "${T}/deploy" checkout -q --detach; advance pinned; converge
  expect "refuses a checkout that is not on main" 1 "not main" 0

  fresh; advance pinned; FETCH_FOR_TEST="${T}/nowhere.git" converge
  expect "refuses when the fetch fails" 1 "could not fetch main" 0

  fresh; advance pinned
  green_tip | sed 's/"name":"Lint","status":"completed","conclusion":"success"/"name":"Lint","status":"completed","conclusion":"failure"/' > "${T}/ci.json"
  converge
  expect "refuses a tip whose CI failed" 1 "CI did not pass" 0
  check "  and records it red" "$(prom tip_ci)" 0

  fresh; advance pinned; mkdir "${T}/elsewhere"; DEPLOY_FOR_TEST="${T}/elsewhere" converge
  expect "refuses to converge any checkout but the deployment one" 1 "refusing to converge" 0

  fresh; advance pinned; converge --stack lab
  expect "refuses a stack nothing pulls" 1 "nothing converges stack 'lab'" 0

  # Another deploy holds the lock: a hand `make up` mid-run, the 2026-10-07 shape.
  # Left alone, not refused: exit 0, said so, and never reached make.
  fresh; advance pinned
  (cd "${T}/deploy" && env -u HOMELAB_DEPLOY_LOCK_HELD bash -c \
     'source scripts/deploy-lock.sh; deploy_lock_acquire observability 1; sleep 4') &
  lock_holder=$!
  sleep 0.5
  HOMELAB_CONVERGE_LOCK_WAIT=1 converge
  wait "${lock_holder}"
  expect "leaves alone a stack another deploy holds the lock for" 0 "still held the deploy lock" 0

  if ((EUID != 0)); then
    fresh; advance pinned; chmod 0555 "${T}/prom"; converge; chmod 0755 "${T}/prom"
    expect "refuses when the record cannot be written" 1 "is not writable" 0
  fi

  # --- the paths that proceed -------------------------------------------
  # smaug's stack: the same gates, and smaug-up.sh where make up would be.
  fresh; advance pinned; converge --stack media
  expect "deploys smaug's stack through smaug-up.sh, not make" 0 "converged to" 1
  check "  and only through it" "$(cat "${T}/make.log")" "smaug-up"
  converge --stack media
  expect "  and is a no-op at the tip it applied" 0 "converged —" 0

  fresh; advance pinned; converge
  expect "deploys a signed fast-forward that CI passed" 0 "converged to" 1
  check "  with the stack named" "$(cat "${T}/make.log")" "up STACK=observability"
  check "  at the tip" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main)"
  check "  recorded verified and applied" "$(prom verified) $(prom unapplied) $(prom tip_ci)" "1 0 1"

  # Straight on from the deploy above. CI now says red: the no-op path must not
  # ask, so it cannot hear it.
  green_tip | sed 's/"conclusion":"success"/"conclusion":"failure"/g' > "${T}/ci.json"
  converge
  expect "does nothing at a tip it already applied, and does not ask CI" 0 "converged —" 0

  # HEAD == main but not what make up last applied: the 2026-10-01 incident.
  # NOT a refusal — the deploy the move skipped is the fix, so it applies.
  fresh; rm -f "$(cd "${T}/deploy" && git rev-parse --path-format=absolute --git-path homelab-applied-observability)"
  converge
  expect "applies a checkout that is at the tip with nothing on record" 0 "nothing on record" 1

  fresh; (cd "${T}/deploy" && printf '%s-dirty\n' "$(git rev-parse HEAD)" > "$(git rev-parse --git-path homelab-applied-observability)")
  converge
  expect "applies a checkout whose last deploy was of a dirty tree" 0 "and now deployed" 1

  fresh; rm -f "$(cd "${T}/deploy" && git rev-parse --path-format=absolute --git-path homelab-applied-observability)"
  converge --dry-run
  expect "a dry run reports the unapplied checkout and applies nothing" 0 "dry run" 0

  fresh; advance pinned
  green_tip | sed 's/"name":"Secret scan","status":"completed","conclusion":"success"/"name":"Secret scan","status":"in_progress","conclusion":null/' > "${T}/ci.json"
  converge
  expect "waits, exit 0, while CI is still running" 0 "CI has not finished" 0

  # --- a tip still in CI, and the commits below it (#1026) ---------------
  # main~N as GitHub has it, and that commit's CI answer.
  at() { git -C "${T}/origin.git" rev-parse "main~$1"; }
  running_ci() { green_tip | sed 's/"name":"Secret scan","status":"completed","conclusion":"success"/"name":"Secret scan","status":"in_progress","conclusion":null/'; }
  red_ci() { green_tip | sed 's/"name":"Lint","status":"completed","conclusion":"success"/"name":"Lint","status":"completed","conclusion":"failure"/'; }
  asks() { grep -c . "${T}/curl.log" 2>/dev/null || echo 0; }

  # The 2026-10-07 shape, one commit deep: the tip running, the merge below it green.
  fresh; advance pinned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  converge
  expect "deploys the newest commit below a running tip that passed" 0 "below a tip still in CI" 1
  check "  at that commit, not the tip" "$(head_of "${T}/deploy")" "$(at 1)"
  check "  recorded one behind, moving, tip unknown" "$(prom behind_commits) $(prom ci_fallback) $(prom tip_ci)" "1 1 -1"
  check "  and applied" "$(prom unapplied) $(prom verified)" "0 1"

  # Straight on: the tip is still running and nothing newer than HEAD has passed.
  converge
  expect "then stays, with nothing newer that passed" 0 "nothing between" 0
  check "  and records it not moving, so DeployBehind can count" "$(prom ci_fallback) $(prom behind_commits)" "0 1"

  # A red commit in the middle is skipped: the green one below it is deployed.
  fresh; advance pinned; advance pinned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  red_ci > "${T}/ci/$(at 1).json"
  converge
  expect "skips a red commit below the tip and deploys the green one under it" 0 "CI did not pass — skipped" 1
  check "  at main~2" "$(head_of "${T}/deploy")" "$(at 2)"

  # A green commit that does not verify is never deployed, whatever its CI says.
  fresh; advance unsigned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  converge
  expect "skips a commit below the tip that does not verify" 0 "did not verify against the pinned key — skipped" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(at 2)"

  # The cap: one ask below the tip, and that one is still running.
  fresh; advance pinned; advance pinned; advance pinned
  running_ci > "${T}/ci.json"
  green_tip > "${T}/ci/$(at 2).json"
  HOMELAB_CONVERGE_WALK=1 converge
  expect "stops at HOMELAB_CONVERGE_WALK, short of the green commit" 0 "caps the walk" 0
  check "  having asked about the tip and one more" "$(asks)" 2

  # An ask that fails stops the walk: the likeliest cause is the API limit.
  fresh; advance pinned; advance pinned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  : > "${T}/ci/$(at 1).fail"
  converge
  expect "stops the walk when an ask fails, and stays" 0 "could not ask CI" 0
  check "  without asking about the commit below it" "$(asks)" 2

  # A tip whose own ask failed is not walked below: the likeliest cause is the
  # API limit, and every ask in a walk spends more of it.
  fresh; advance pinned; advance pinned
  : > "${T}/ci/$(at 0).fail"
  converge
  expect "does not walk when the ask about the tip failed" 0 "not walking below it" 0
  check "  having asked once" "$(asks)" 1

  # The cap counts every commit looked at, not only those asked about: with a
  # cap of one, an unsigned commit uses it up and the green one below is not
  # reached.
  fresh; advance pinned; advance unsigned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  HOMELAB_CONVERGE_WALK=1 converge
  expect "counts a skipped commit against HOMELAB_CONVERGE_WALK" 0 "caps the walk" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(at 3)"

  # A fallback whose make up failed freezes the stack (ADR-0164). Once a
  # person unfreezes it, that commit is applied again though nothing newer has
  # passed: the walk offers HEAD itself when it is unapplied.
  fresh; advance pinned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  : > "${T}/make-fails"
  converge
  expect "a fallback whose make up fails exits non-zero" 1 "is now frozen" 1
  check "  moved, and recorded unapplied and frozen" \
    "$(head_of "${T}/deploy") $(prom unapplied) $(prom ci_fallback) $(prom frozen)" "$(at 1) 1 0 1"
  rm -f "${T}/make-fails"
  converge
  expect "then the next run, frozen, reaches no make" 0 "is frozen, so this run applies nothing" 0
  check "  and still records frozen and unapplied" "$(prom frozen) $(prom unapplied)" "1 1"
  converge --unfreeze
  expect "unfrozen, it re-applies that commit" 0 "now deployed" 1
  check "  and records it applied, moving, one behind, thawed" \
    "$(prom unapplied) $(prom ci_fallback) $(prom behind_commits) $(prom frozen)" "0 1 1 0"

  # A dry run says what it would deploy, and records no fallback: nothing moved.
  fresh; advance pinned; advance pinned
  running_ci > "${T}/ci/$(at 0).json"
  converge --dry-run
  expect "a dry run reports the fallback and applies nothing" 0 "dry run" 0
  check "  and records it not moving" "$(head_of "${T}/deploy") $(prom ci_fallback)" "$(at 2) 0"

  fresh; advance pinned; HOMELAB_CONVERGE_APPLY=0 converge
  expect "HOMELAB_CONVERGE_APPLY=0 reports and applies nothing" 0 "dry run" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"
  check "  and records report-only" "$(prom apply_enabled) $(prom behind_commits)" "0 1"

  fresh; advance unsigned; converge --allow-unsigned
  expect "--allow-unsigned deploys an unsigned tip" 0 "converged to" 1
  check "  and records it unverified" "$(prom verified)" 0

  fresh; advance pinned
  green_tip | sed 's/"conclusion":"success"/"conclusion":"failure"/g' > "${T}/ci.json"
  converge --allow-red
  expect "--allow-red deploys a tip whose CI failed" 0 "converged to" 1

  # --- what a deploy may skip, and the quiet window ------------------------
  applied_of() { (cd "${T}/deploy" && ./scripts/record-applied.sh --read observability); }

  fresh; advance_files docs/runbooks/x.md README.md .github/workflows/ci.yml; converge
  expect "a change only to docs, Markdown and CI moves without make up" 0 "nothing was redeployed" 0
  check "  and is at the tip" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main)"
  check "  and records it applied" "$(applied_of) $(prom unapplied)" "$(head_of "${T}/deploy") 0"

  fresh; advance_files docs/x.md stacks/observability/compose.yaml; converge
  expect "a change that also touches a stack deploys" 0 "converged to" 1

  fresh; advance_files stacks/sensitive/compose.yaml; converge
  expect "another stack's files still deploy, since a stack can mount them" 0 "converged to" 1

  fresh; advance_files scripts/x.sh; converge
  expect "a change to scripts/ deploys" 0 "converged to" 1

  # Moved by hand past a docs-only commit, never deployed: HEAD is not what is
  # running, so it deploys rather than trusting the diff.
  fresh; advance_files docs/x.md
  git -C "${T}/deploy" fetch -q "${T}/origin.git" main && git -C "${T}/deploy" merge -q --ff-only FETCH_HEAD
  converge
  expect "an unapplied HEAD deploys even when its change is docs only" 0 "now deployed" 1

  # A runtime file moved into docs/ is a deletion from the live config.
  fresh; advance_files stacks/observability/old.yaml; converge
  mkdir -p "${T}/work/docs"
  git -C "${T}/work" mv stacks/observability/old.yaml docs/old.yaml
  git -C "${T}/work" commit -q -S"${PIN}" -m "move a runtime file to docs"
  git -C "${T}/work" push -q "${T}/origin.git" HEAD:main
  converge
  expect "a file renamed out of stacks/ into docs/ deploys" 0 "converged to" 1

  # A deploy that failed part way, then a commit that reverts it and adds docs:
  # the diff from the record is docs only, but the host is half the failed
  # revision and must be deployed back, once a person has unfrozen it.
  fresh; advance_files stacks/observability/compose.yaml
  : > "${T}/make-fails"; converge; rm -f "${T}/make-fails"
  git -C "${T}/work" revert --no-edit HEAD >/dev/null
  git -C "${T}/work" commit -q --amend --no-edit -S"${PIN}"
  git -C "${T}/work" push -q "${T}/origin.git" HEAD:main
  advance_files docs/after-revert.md
  converge --unfreeze
  expect "after a failed deploy, a revert plus docs still deploys" 0 "converged to" 1

  # --- a failed deploy freezes the stack (ADR-0164) -----------------------
  fresh; advance pinned; : > "${T}/make-fails"; converge; rm -f "${T}/make-fails"
  expect "a make up that fails freezes the stack and exits non-zero" 1 "is now frozen" 1
  check "  and the record names the revision and the cause" \
    "$(grep -c "^revision=$(head_of "${T}/deploy")\$" "$(freeze_file)") $(grep -c '^reason=make up exited 1$' "$(freeze_file)")" "1 1"
  check "  and homelab_deploy_frozen is 1" "$(prom frozen)" 1
  check "  and the failed deploy's output is kept beside it" \
    "$(grep -c 'make stub: up failed' "$(freeze_file).log") $(grep -c "^log=$(freeze_file).log\$" "$(freeze_file)")" "1 1"
  advance pinned; converge
  expect "a fix merged while frozen is fetched but not applied" 0 "applies nothing" 0
  check "  so the checkout stays on the failed revision" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"
  check "  and records how far behind it now is" "$(prom behind_commits) $(prom frozen)" "1 1"
  converge --unfreeze
  expect "unfrozen, the next run applies the fix" 0 "converged to" 1
  check "  and records the thaw" "$(prom frozen) $(prom unapplied) $(prom behind_commits)" "0 0 0"
  converge --unfreeze
  expect "--unfreeze on a stack that is not frozen says so and converges" 0 "was not frozen" 0

  # A dry run, and report-only mode, apply nothing, so --unfreeze there leaves
  # the record: clearing it would free the next timer run to retry.
  fresh; advance pinned; : > "${T}/make-fails"; converge; rm -f "${T}/make-fails"
  converge --unfreeze --dry-run
  expect "--unfreeze in a dry run keeps the record" 0 "the record stays" 0
  check "  still frozen" "$(test -f "$(freeze_file)" && echo record)" "record"
  HOMELAB_CONVERGE_APPLY=0 converge --unfreeze
  expect "--unfreeze in report-only mode keeps the record" 0 "the record stays" 0
  check "  still frozen" "$(test -f "$(freeze_file)" && echo record)" "record"

  # A run killed part way through make up (the unit's TimeoutStartSec) leaves
  # the record written before the deploy, so the next run does not retry it.
  fresh; advance pinned; : > "${T}/make-hangs"
  WRAP="timeout -s TERM 2" converge
  rm -f "${T}/make-hangs"; sleep 3
  check "a deploy killed part way leaves the stack frozen" \
    "$(grep -c '^reason=make up did not finish' "$(freeze_file)" 2>/dev/null)" 1
  converge
  expect "  and the next run applies nothing" 0 "applies nothing" 0

  # Unfrozen onto a revision that fails again freezes it again.
  fresh; advance pinned; : > "${T}/make-fails"; converge
  converge --unfreeze
  expect "a second failure after --unfreeze freezes it again" 1 "is now frozen" 1
  check "  and records frozen" "$(prom frozen) $(test -f "$(freeze_file)" && echo record)" "1 record"
  rm -f "${T}/make-fails"

  # Frozen, a stopped service is still started: the freeze holds deploys, not
  # the stack's running state.
  fresh; : > "${T}/make-fails"; advance pinned; converge; rm -f "${T}/make-fails"
  container prometheus exited unless-stopped 60
  converge
  expect "a frozen stack still starts a stopped service" 0 "applies nothing" 0
  check "  and started it, under the backup lock" "$(cat "${T}/docker.log")" "prometheus"

  fresh; advance_files stacks/observability/compose.yaml
  HOMELAB_CONVERGE_QUIET=21:30-06:30 CONVERGE_NOW=23:10 converge
  expect "inside a quiet window that wraps midnight, a deploy waits" 0 "quiet window" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"
  check "  and records it deferred, not stuck" "$(prom deferred) $(prom behind_commits)" "1 1"

  fresh; advance_files stacks/observability/compose.yaml
  HOMELAB_CONVERGE_QUIET=21:30-06:30 CONVERGE_NOW=05:59 converge
  expect "the window holds past midnight" 0 "quiet window" 0

  fresh; advance_files stacks/observability/compose.yaml
  HOMELAB_CONVERGE_QUIET=21:30-06:30 CONVERGE_NOW=06:30 converge
  expect "the first run after the window deploys" 0 "converged to" 1
  check "  and records nothing deferred" "$(prom deferred)" "0"

  fresh; advance_files stacks/observability/compose.yaml
  HOMELAB_CONVERGE_QUIET=01:00-05:00 CONVERGE_NOW=12:00 converge
  expect "a window that does not wrap leaves midday alone" 0 "converged to" 1

  fresh; advance_files docs/x.md
  HOMELAB_CONVERGE_QUIET=21:30-06:30 CONVERGE_NOW=23:10 converge
  expect "a docs-only change moves inside the window, since it restarts nothing" 0 "nothing was redeployed" 0

  fresh; advance pinned; HOMELAB_CONVERGE_QUIET=9pm-6am converge
  expect "a malformed window fails loudly" 1 "must be HH:MM-HH:MM" 0

  fresh; advance_files stacks/observability/compose.yaml
  CURL_STDIN_LOG="${T}/curl-stdin.log" CONVERGE_GITHUB_TOKEN=github_pat_fixture converge
  expect "with a token, CI is still asked and the tip deploys" 0 "converged to" 1
  check "  and the token is not on curl's command line" "$(grep -c github_pat_fixture "${T}/curl-args.log")" "0"
  check "  but reaches curl on stdin" "$(grep -c 'Bearer github_pat_fixture' "${T}/curl-stdin.log")" "1"

  # --- the hold on code (ADR-0207) ---------------------------------------
  # The clock is CONVERGE_EPOCH; 240 minutes is 14400 seconds. Every fixture
  # above runs with the hold off, so this block is the only one that meets it.
  T0=1000000
  fresh; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  expect "code merged to main is held, not deployed" 0 "is held until" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"
  check "  and records the hold and when it ends" "$(prom code_hold) $(prom hold_until_timestamp_seconds)" "1 $((T0 + 14400))"
  check "  and says how to release or freeze it" "$(grep -c 'make converge-release STACK=observability\|make converge-freeze STACK=observability' <<<"${OUT}")" "2"
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 14399))" converge
  expect "  a second before the hold ends, it still waits" 0 "is held until" 0
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 14400))" converge
  expect "  and the first run after it deploys" 0 "converged to" 1
  check "  and records nothing held" "$(prom code_hold) $(prom hold_until_timestamp_seconds)" "0 0"

  # smaug has no make, so what it is told to paste is converge.sh itself.
  # The fixture has nothing applied for media yet, so the commit below the held
  # one deploys: smaug-up.sh is reached, and the held commit still waits.
  fresh; advance_files stacks/media/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --stack media
  expect "code held on smaug" 0 "is held until" 1
  check "  and it still waits" "$(prom code_hold) $(prom behind_commits)" "1 1"
  check "  names commands smaug can run, and no make target" \
    "$(grep -c -- "/bin/bash scripts/converge.sh --stack media --release\$\|/bin/bash scripts/converge.sh --stack media --freeze 'not mine'\$" <<<"${OUT}") $(grep -c 'make converge' <<<"${OUT}" || :)" "2 0"
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --stack media --freeze "not mine"
  check "  and so do the two lines that say how to unfreeze it" \
    "$(grep -c -- '/bin/bash scripts/converge.sh --stack media --unfreeze$' <<<"${OUT}") $(grep -c 'make converge' <<<"${OUT}" || :)" "2 0"

  fresh; advance_files docs/x.md
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  expect "a docs-only merge is not held" 0 "nothing was redeployed" 0
  check "  and records nothing held" "$(prom code_hold)" "0"

  fresh; advance_files docs/first.md; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  expect "a docs merge in front of held code still moves" 0 "is held until" 0
  check "  as far as the held commit, and no further" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~1)"
  check "  and records the hold" "$(prom code_hold) $(prom behind_commits)" "1 1"

  # F0718: the hold lowers TARGET to a commit the tip's signature check never
  # looked at. An unsigned one there is refused as an unsigned tip is, and
  # only --allow-unsigned moves the host onto it.
  fresh; advance unsigned; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  expect "refuses an unsigned commit below held code" 1 "below the held code, did not verify" 0
  check "  and stays where it was" "$(head_of "${T}/deploy")" "$(git -C "${T}/origin.git" rev-parse main~2)"
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --allow-unsigned
  expect "  --allow-unsigned deploys it, and still holds the code" 0 "continuing because --allow-unsigned" 1
  check "  as far as the held commit" "$(head_of "${T}/deploy") $(prom code_hold)" "$(git -C "${T}/origin.git" rev-parse main~1) 1"

  # F0717: the setting is recorded, so a hold turned off is visible.
  check "the configured hold is recorded" "$(prom hold_minutes)" "240"
  fresh; advance pinned; converge
  check "  and a hold of 0 is recorded as 0" "$(prom hold_minutes)" "0"

  # A second code merge seen two hours later keeps its own clock, and a later
  # run never restarts the first one's.
  fresh; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  advance_files scripts/x.sh
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 7200))" converge
  expect "a second code merge waits behind the first" 0 "is held until" 0
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 14400))" converge
  expect "  the first deploys when its own hold ends" 0 "converged to" 1
  check "  and the second still waits" "$(head_of "${T}/deploy") $(prom code_hold) $(prom hold_until_timestamp_seconds)" \
    "$(git -C "${T}/origin.git" rev-parse main~1) 1 $((T0 + 7200 + 14400))"

  fresh; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --release
  expect "--release applies held code at once" 0 "converged to" 1
  check "  and records who released what" "$(cd "${T}/deploy" && sed -n 's/^revision=//p' "$(git rev-parse --git-path homelab-release-observability)")" \
    "$(git -C "${T}/origin.git" rev-parse main)"
  advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge
  expect "  and covers nothing merged after it" 0 "is held until" 0

  fresh; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --release --dry-run
  expect "--release in a dry run records no release" 0 "the release is not recorded" 0
  check "  and the code stays held" "$(prom code_hold)" "1"

  fresh; advance_files stacks/observability/compose.yaml
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="${T0}" converge --freeze "not mine"
  expect "--freeze stops the host applying anything" 0 "froze observability" 0
  check "  and records it frozen, with the reason" "$(prom frozen) $(grep -c 'reason=frozen by hand by .*: not mine' "$(freeze_file)")" "1 1"
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 14400))" converge
  expect "  and the hold ending does not deploy it" 0 "is frozen" 0
  HOLD_FOR_TEST=240 EPOCH_FOR_TEST="$((T0 + 14400))" converge --unfreeze
  expect "  until a person unfreezes it" 0 "converged to" 1

  fresh; advance pinned; converge --freeze "x" --unfreeze
  expect "--freeze with --unfreeze is refused" 1 "--freeze goes alone" 0

  fresh; advance pinned; HOLD_FOR_TEST=4h converge
  expect "a malformed hold fails loudly" 1 "must be minutes" 0

  # --- stopped services (ADR-0087) ---------------------------------------
  # The 2026-10-07 shape: at a tip already applied, production alloy killed two
  # hours ago. Beside it, what must NOT be started: a scratch project's alloy
  # from the same image, a one-shot that finished, and a one-off `compose run`.
  # And one running service, which must not be counted.
  started() { tr '\n' ' ' < "${T}/docker.log" | sed 's/ $//'; }
  fresh
  container alloy exited unless-stopped 120
  container syslogcheck-alloy exited unless-stopped 120 "${T}/elsewhere/stacks/observability"
  container prune-once exited no 120
  container run-once exited unless-stopped 120 "${T}/deploy/stacks/observability" True
  container prometheus running unless-stopped 0
  converge
  expect "starts a stack service killed two hours ago, at a tip already applied" 0 "started alloy" 0
  check "  and only that one" "$(started)" "alloy"
  check "  and records it" "$(prom services_revived) $(prom services_stopped)" "1 0"

  fresh; container alertmanager exited unless-stopped 5; converge
  expect "leaves one stopped five minutes ago, as a runbook's deliberate stop" 0 "leaving it until" 0
  check "  and does not start it" "$(started)" ""
  check "  and counts it as left stopped" "$(prom services_revived) $(prom services_stopped)" "0 1"

  fresh; container alloy exited unless-stopped 120
  printf '# restoring loki by hand, #NNN\nalloy\n' > "$(cd "${T}/deploy" && git rev-parse --path-format=absolute --git-path homelab-hold-observability)"
  converge
  expect "leaves a service the hold file names" 0 "held by" 0
  check "  and counts it, so a forgotten hold still shows" "$(started) $(prom services_stopped)" " 1"

  fresh; container alloy exited unless-stopped 120
  printf '*\n' > "$(cd "${T}/deploy" && git rev-parse --path-format=absolute --git-path homelab-hold-observability)"
  converge
  check "a hold of * holds every service" "$(started)" ""

  if command -v flock >/dev/null 2>&1; then
    fresh; container grafana exited unless-stopped 120
    mkdir -p "${T}/deploy/backups/volumes"
    flock "${T}/deploy/backups/volumes/.lock" sleep 30 & holder=$!
    sleep 0.3
    converge
    kill "${holder}" 2>/dev/null; wait "${holder}" 2>/dev/null || :
    expect "starts nothing while a backup holds its lock" 0 "a backup holds" 0
    check "  and starts nothing" "$(started)" ""
  fi

  fresh; container alloy exited unless-stopped 120; converge --dry-run
  expect "a dry run says what it would start and starts nothing" 0 "would start alloy" 0
  check "  and starts nothing" "$(started)" ""

  # The 06:26 run that day was on this path, not the no-op one.
  fresh; container alloy exited unless-stopped 120; advance pinned
  green_tip | sed 's/"name":"Secret scan","status":"completed","conclusion":"success"/"name":"Secret scan","status":"in_progress","conclusion":null/' > "${T}/ci.json"
  converge
  expect "starts it while waiting on CI" 0 "CI has not finished" 0
  check "  started" "$(started)" "alloy"

  fresh; container alloy exited unless-stopped 120; advance pinned; : > "${T}/deploy/stray"; converge
  expect "starts it even when it refuses a dirty tree" 1 "uncommitted changes" 0
  check "  started" "$(started)" "alloy"

  # A profile compose does not count as active — the `capture` renderer — is
  # neither started nor counted, however long it has been stopped.
  fresh; container alloy running unless-stopped 0; container renderer exited unless-stopped 120
  printf 'alloy\n' > "${T}/services"
  converge
  check "a profile-gated service that is not active is left alone" "$(started) $(prom services_stopped)" " 0"

  for broken in compose-fails ps-fails inspect-fails; do
    fresh; container alloy exited unless-stopped 120; : > "${T}/${broken}"; converge
    expect "carries on when docker ${broken%-fails} fails" 0 "not checking for stopped services" 0
    check "  starts nothing and records unmeasured, not zero" \
      "$(started) $(prom services_revived) $(prom services_stopped)" " -1 -1"
  done

  fresh; container alloy exited unless-stopped 120; : > "${T}/docker-down"; converge
  expect "carries on when docker cannot be asked" 0 "docker cannot be asked" 0
  check "  and records unmeasured, not zero" "$(prom services_revived) $(prom services_stopped)" "-1 -1"

  unset GNUPGHOME GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM
}

DRY_RUN=0
ALLOW_UNSIGNED=0
ALLOW_RED=0
UNFREEZE=0
RELEASE=0
FREEZE_REASON=""
DRY_ASKED=0
DEPLOY_STACK="observability"
while (($#)); do
  case "$1" in
    --self-test)      self_test; exit $? ;;
    --dry-run)        DRY_RUN=1; DRY_ASKED=1 ;;
    --allow-unsigned) ALLOW_UNSIGNED=1 ;;
    --allow-red)      ALLOW_RED=1 ;;
    --unfreeze)       UNFREEZE=1 ;;
    --release)        RELEASE=1 ;;
    --freeze)         [[ $# -ge 2 && -n "$2" ]] || die "--freeze needs a reason"
                      FREEZE_REASON="$2"; shift ;;
    --stack)          [[ $# -ge 2 ]] || die "--stack needs a value"
                      DEPLOY_STACK="$2"; shift ;;
    --stack=*)        DEPLOY_STACK="${1#--stack=}" ;;
    -h|--help)        usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
  shift
done
[[ -z "${FREEZE_REASON}" ]] || ((UNFREEZE == 0 && RELEASE == 0)) \
  || die "--freeze goes alone: not with --unfreeze or --release"

# What `make up` deploys here, named rather than left to the Makefile's default,
# because the applied-revision record is per stack and must be the one read.
#
# And the checkout that stack actually runs from. Same rule, same reasoning and
# the same refusal as scripts/install-timers.sh: `make render` writes into
# .rendered/ under the tree it is run from, and no container mounts a worktree's
# copy — so converging a second clone would report success while changing
# nothing the stack can see.
#
# Three stacks pull, on three hosts (#533, ADR-0148). The monitoring host's
# checkout is robo's and is pinned by name. trinity's operator is written <you>
# by the build runbook, so its checkout is the one under the running user's
# home — the same derivation as install-timers.sh's sensitive profile, which
# renders the unit that runs this. smaug's is root's, on the pool and outside
# every home, so nothing an account other than root can edit is what root
# runs; scripts/smaug-converge.sh runs this from TrueNAS's cron. Any other
# stack is pushed to (ADR-0021), not pulled, and is refused here rather than
# converged from a root nobody chose.
case "${DEPLOY_STACK}" in
  observability) DEPLOY_ROOT="/home/robo/code/Gerrrt/HomeLab" ;;
  sensitive)     DEPLOY_ROOT="${HOME:?}/code/Gerrrt/HomeLab" ;;
  media)         DEPLOY_ROOT="/mnt/erebor/apps/converge/HomeLab" ;;
  *) die "nothing converges stack '${DEPLOY_STACK}' — only observability (prometheus), sensitive (trinity) and media (smaug) pull" ;;
esac

# What deploys the stack: `make up`, everywhere it exists. smaug has no make
# and no sops, and the media stack has no secrets to render (#528), so there
# scripts/smaug-up.sh is the same step — the stack's .env from .env.example,
# the one built image, `docker compose up -d`, then record-applied.sh, under
# the same deploy lock (ADR-0148).
apply_stack() {
  if [[ "${DEPLOY_STACK}" == "media" ]]; then
    ./scripts/smaug-up.sh
  else
    make up STACK="${DEPLOY_STACK}"
  fi
}

# The command a person pastes here to release, freeze or unfreeze this stack.
# The make target where there is a make. smaug has none, so there it is the line
# in docs/runbooks/converge-the-host.md, with the directories
# scripts/smaug-converge.sh sets: root's shell has neither of them.
hand_command() {  # release | unfreeze | freeze <reason>
  local verb="$1" reason=""
  if [[ "${DEPLOY_STACK}" == "media" ]]; then
    [[ -z "${2:-}" ]] || reason=" '$2'"
    printf 'cd %s && TEXTFILE_DIR=/mnt/erebor/apps/textfile GNUPGHOME=/mnt/erebor/apps/converge/gnupg /bin/bash scripts/converge.sh --stack media --%s%s' \
      "${DEPLOY_ROOT}" "${verb}" "${reason}"
  else
    [[ -z "${2:-}" ]] || reason=" REASON='$2'"
    printf 'make converge-%s STACK=%s%s' "${verb}" "${DEPLOY_STACK}" "${reason}"
  fi
}

# apply_stack, and on failure the freeze record (ADR-0164), then exit non-zero
# so the run also shows as ScheduledJobFailed. Written to a temp and renamed,
# as the record is, so a half-written freeze is never read.
#
# THE RECORD IS WRITTEN BEFORE THE DEPLOY, NOT AFTER IT. A run killed part
# way (the unit's TimeoutStartSec, a reboot, a person's ^C) never reaches a
# line after `make up`, and a half-applied stack retried on the next timer or
# kick is the very thing the freeze exists to stop. So the record goes down
# first, saying the deploy did not finish, and only a deploy that exits 0
# takes it away again; one that exits non-zero rewrites the reason.
#
# THE DEPLOY'S OUTPUT IS KEPT BESIDE IT, in homelab-freeze-<stack>.log. A
# frozen run applies nothing, so it never shows the error again, and smaug has
# no journal: smaug-converge.sh replaces last-run.log every run. The output
# still reaches the journal or that log as it happens, through tee.
write_freeze() {
  local tmp="${FREEZE_FILE}.$$"
  {
    # Neutral on purpose: a failed deploy and `--freeze` both write here, and
    # the reason line below says which (ADR-0164).
    printf '# converge.sh froze %s (ADR-0164); the reason line says why.\n' "${DEPLOY_STACK}"
    printf '# Find the cause, fix it forward on main, then unfreeze (docs/runbooks/converge-the-host.md).\n'
    printf 'revision=%s\n' "$(git rev-parse HEAD)"
    printf 'at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'reason=%s\n' "$1"
    printf 'log=%s\n' "${FREEZE_LOG}"
  } > "${tmp}"
  mv -f "${tmp}" "${FREEZE_FILE}"
}

deploy_or_freeze() {
  local rc=0 what="make up"
  [[ "${DEPLOY_STACK}" == "media" ]] && what="smaug-up.sh"
  write_freeze "${what} did not finish: the run was interrupted or timed out"
  FROZEN=1
  apply_stack 2>&1 | tee "${FREEZE_LOG}" || rc=$?
  if ((rc == 0)); then
    rm -f -- "${FREEZE_FILE}" "${FREEZE_LOG}"
    FROZEN=0
    return 0
  fi
  write_freeze "${what} exited ${rc}"
  die "applying ${REVISION} failed (exit ${rc}), and ${DEPLOY_STACK} is now frozen: every run is report-only until
  $(hand_command unfreeze)
The record is ${FREEZE_FILE}; the deploy's output is ${FREEZE_LOG}."
}

# The self-test's seams (#854). After the stack refusal, so the fixture still
# meets it, and before every other one, so it meets those against its own
# repository. The REPO_ROOT == DEPLOY_ROOT check stays real: the fixture runs a
# copy of this script committed inside the repository it converges.
# The clocks too (F0717): a host's own environment must not be able to move
# the hold's clock or the quiet window's without saying so.
TEST_EPOCH=""
TEST_NOW=""
if [[ -n "${CONVERGE_UNSAFE_SELF_TEST:-}" ]]; then
  TEST_EPOCH="${CONVERGE_EPOCH:-}"
  TEST_NOW="${CONVERGE_NOW:-}"
  DEPLOY_ROOT="${CONVERGE_DEPLOY_ROOT:-${DEPLOY_ROOT}}"
  FETCH_URL="${CONVERGE_FETCH_URL:-${FETCH_URL}}"
  SIGNING_FPR="${CONVERGE_SIGNING_FPR:-${SIGNING_FPR}}"
  warn "CONVERGE_UNSAFE_SELF_TEST is set — converging ${DEPLOY_ROOT} from ${FETCH_URL}, trusting ${SIGNING_FPR}"
fi

# The report-only switch, so the timer can be installed and watched before it is
# allowed to act. Folded into DRY_RUN rather than given a second code path —
# two ways to not-apply is two things to get wrong.
#
# APPLY_ENABLED is tracked SEPARATELY from DRY_RUN, and the distinction is the
# whole reason it exists. DRY_RUN is also set by --dry-run, which is a human
# asking a question; this is a property of how the host is configured. Only the
# second is worth recording, because only the second persists after the run and
# explains why a host stays behind.
#
# Without it, DeployBehind can only say "it is refusing, OR report-only is set",
# and telling those apart means someone with shell access reading a file in
# /etc that nothing else in this repository tracks. That is precisely the shape
# of unrecorded state #99 is about, so the mode goes in the record with
# everything else.
APPLY_ENABLED=1
if [[ "${HOMELAB_CONVERGE_APPLY:-1}" == "0" ]]; then
  info "HOMELAB_CONVERGE_APPLY=0 — reporting only, nothing will be applied"
  DRY_RUN=1
  APPLY_ENABLED=0
fi

# ---------------------------------------------------------------------------
# What a deploy may skip, and when it may wait
# ---------------------------------------------------------------------------
#
# Paths no stack's `make up` reads. A change made only of these moves the
# checkout and records it applied, with no `make up`, because every `make up`
# on the sensitive stack restarts Home Assistant (#1573) and a docs-only merge
# should not. A deny-list, so a path nobody thought about still deploys:
# docs, Markdown anywhere, CI and agent config, and the lab's build tooling
# (ansible/, packer/, tofu/), which runs from phoenix by hand and never from a
# deploy. stacks/<other>/ is NOT here: a stack can mount another stack's config
# (check_image_pins.py says which), so a change there still deploys.
SKIP_PATHS_RE='^(docs/|\.github/|\.claude/|ansible/|packer/|tofu/)|\.md$'

# 0 when every path changed between <from> and <to> is one make up never reads.
# Anything it cannot answer deploys: no record of what was applied, a record
# that is not an ancestor (a dirty-tree record never is), or an empty change
# set, which proves nothing about what is running.
#
# Only ever asked when HEAD is the applied revision (UNAPPLIED 0), so <from>
# describes what is running. After a make up that failed part way, HEAD is
# ahead of the record and the containers may be half the new revision's: a
# later commit that reverts it and adds docs diffs as docs-only from the
# record, yet the host still needs a deploy to undo the half. So any unapplied
# state deploys, and the skip waits for a deploy that finished.
#
# --no-renames: with rename detection a file moved from stacks/ to docs/ is
# listed by its new path only, and its removal from the live config would
# read as a docs change.
nothing_to_apply() {
  local from="$1" to="$2" changed
  [[ -n "${from}" ]] || return 1
  git merge-base --is-ancestor "${from}" "${to}" 2>/dev/null || return 1
  changed="$(git diff --no-renames --name-only "${from}" "${to}")" || return 1
  [[ -n "${changed}" ]] || return 1
  ! grep -qvE "${SKIP_PATHS_RE}" <<<"${changed}"
}

# The quiet window. Validated here so a typo fails every run loudly instead of
# quietly never deferring.
QUIET="${HOMELAB_CONVERGE_QUIET:-}"
if [[ -n "${QUIET}" ]]; then
  [[ "${QUIET}" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$ ]] \
    || die "HOMELAB_CONVERGE_QUIET must be HH:MM-HH:MM, not '${QUIET}'"
fi
# 0 inside the window. CONVERGE_NOW (HH:MM), as TEST_NOW, is the self-test's clock.
in_quiet() {
  [[ -n "${QUIET}" ]] || return 1
  local now start end
  now="${TEST_NOW:-$(date +%H:%M)}"
  now="${now/:/}"
  start="${QUIET%-*}"
  start="${start/:/}"
  end="${QUIET#*-}"
  end="${end/:/}"
  if ((10#${start} <= 10#${end})); then
    ((10#${now} >= 10#${start} && 10#${now} < 10#${end}))
  else
    ((10#${now} >= 10#${start} || 10#${now} < 10#${end}))
  fi
}

# ---------------------------------------------------------------------------
# The hold on code (ADR-0207)
# ---------------------------------------------------------------------------
#
# A GitHub account that can merge can put code on this host, and the signature
# and CI gates both pass for it, because both are GitHub's word. The hold gives
# the owner time to see that a merge happened before it runs: every first-parent
# commit whose OWN change reaches a path make up reads waits HOLD_MINUTES from
# the first run that saw it, and the phone is told at once. Validated here so a
# typo fails every run loudly instead of quietly turning the hold off.
HOLD_MINUTES="${HOMELAB_CONVERGE_HOLD_MINUTES:-240}"
[[ "${HOLD_MINUTES}" =~ ^[0-9]+$ ]] \
  || die "HOMELAB_CONVERGE_HOLD_MINUTES must be minutes, not '${HOLD_MINUTES}'"

now_epoch() { printf '%s\n' "${TEST_EPOCH:-$(date +%s)}"; }

# Who asked for a release or a freeze: the account, and the address an SSH
# session came from, so the record says whether it was a workstation in the
# admin range or something that should not have had a shell here at all.
who_asked() {
  local from="${SSH_CONNECTION:-}"
  from="${from%% *}"
  # A local console has no SSH_CONNECTION.
  printf '%s from %s\n' "$(id -un)" "${from:-the console}"
}

# 0 when commit <c>'s own change, against its first parent, touches a path make
# up reads. The same deny-list as nothing_to_apply, so "code" here and "needs a
# deploy" there are one definition. A commit it cannot diff counts as code.
is_code() {
  local changed
  changed="$(git diff --no-renames --name-only "$1^1" "$1" 2>/dev/null)" || return 0
  [[ -n "${changed}" ]] || return 1
  grep -qvE "${SKIP_PATHS_RE}" <<<"${changed}"
}

# When this host first saw <c>, in epoch seconds; empty if it never has.
seen_at() {
  [[ -f "${SEEN_FILE}" ]] || return 0
  awk -v c="$1" '$1 == c { print $2; exit }' "${SEEN_FILE}"
}

# Note the first sighting of every first-parent commit in <base>..<tip>, and
# forget the ones at or below <base>, which are applied and need no clock. A
# time already on record is kept: a later run never restarts a hold, and never
# shortens one either. Written to a temp and renamed, as the record is.
note_seen() {
  local base="$1" tip="$2" now c t tmp
  now="$(now_epoch)"
  tmp="${SEEN_FILE}.$$"
  : > "${tmp}"
  while read -r c; do
    [[ -n "${c}" ]] || continue
    t="$(seen_at "${c}")"
    printf '%s %s\n' "${c}" "${t:-${now}}" >> "${tmp}"
  done < <(git rev-list --first-parent "${base}..${tip}")
  mv -f "${tmp}" "${SEEN_FILE}"
}

# 0 when the owner released <c>: it is at or below the revision the release
# record names.
released() {
  local r
  [[ -f "${RELEASE_FILE}" ]] || return 1
  r="$(sed -n 's/^revision=//p' "${RELEASE_FILE}" | head -n 1)"
  [[ -n "${r}" ]] && git merge-base --is-ancestor "$1" "${r}" 2>/dev/null
}

# Walk <base>..TARGET oldest first and stop at the first code commit that is
# neither released nor past its hold. TARGET becomes the newest commit below
# it, or HEAD when that is not ahead of HEAD, so everything in front of held
# code still deploys. HOLD_ALL is 1 when the held commit is already in HEAD,
# a checkout moved by hand past what was applied: then nothing applies.
hold_select() {
  local base="$1" c last="" until seen now held="" n=0
  ((HOLD_MINUTES > 0)) || return 0
  now="$(now_epoch)"
  while read -r c; do
    [[ -n "${c}" ]] || continue
    if is_code "${c}" && ! released "${c}"; then
      seen="$(seen_at "${c}")"
      until=$(( ${seen:-${now}} + HOLD_MINUTES * 60 ))
      if ((until > now)); then
        held="${c}"
        CODE_HOLD=1
        HOLD_UNTIL="${until}"
        break
      fi
    fi
    last="${c}"
  done < <(git rev-list --first-parent --reverse "${base}..${TARGET}")
  [[ -n "${held}" ]] || return 0

  n="$(git rev-list --first-parent --count "${held}^1..${TIP}")"
  warn "code merged to ${BRANCH} is held until $(date -d "@${HOLD_UNTIL}" '+%Y-%m-%d %H:%M %Z') (ADR-0207), from $(git rev-parse --short=12 "${held}"):"
  git --no-pager log --first-parent --oneline --no-decorate "${held}^1..${TIP}" | sed 's/^/     /' >&2
  warn "${n} commit(s) wait. To apply them now, from a shell on this host: $(hand_command release)"
  warn "if you did not merge them: $(hand_command freeze 'not mine')"

  if git merge-base --is-ancestor "${held}" HEAD; then
    HOLD_ALL=1
    TARGET="$(git rev-parse HEAD)"
  elif [[ -n "${last}" ]] && git merge-base --is-ancestor HEAD "${last}"; then
    TARGET="${last}"
  else
    TARGET="$(git rev-parse HEAD)"
  fi
  target_verified=0
  verify_commit "${TARGET}" && target_verified=1
  # The tip verified above, but the commit the hold lowered TARGET to is a
  # different one, and it is the one make up would run. The same refusal as
  # the tip's: no deploy of a commit that did not verify unless --allow-unsigned
  # says so (F0718). Staying on HEAD needs no signature; HEAD is already here.
  if ((target_verified == 0)) && [[ "${TARGET}" != "$(git rev-parse HEAD)" ]]; then
    if ((ALLOW_UNSIGNED)); then
      warn "${TARGET}, below the held code, did not verify — continuing because --allow-unsigned was passed"
    else
      die "${TARGET}, the newest commit below the held code, did not verify against the pinned key.

The host stays on ${REVISION}. Look at it before deploying it:
  git -C ${DEPLOY_ROOT} log --show-signature -1 ${TARGET}
To deploy it anyway, deliberately and by hand:
  ${DEPLOY_ROOT}/scripts/converge.sh --stack ${DEPLOY_STACK} --allow-unsigned"
    fi
  fi
  return 0
}

# ---------------------------------------------------------------------------
# The record
# ---------------------------------------------------------------------------
#
# Same contract as scripts/run-scheduled.sh, and for the same reasons: written
# to a temp in the SAME directory then renamed, because rename(2) is atomic
# within a filesystem and a truncating write exposes a half-file to the
# collector; mode set explicitly, because Alloy runs with cap_drop [ALL] and so
# obeys the mode; a missing directory warns and a non-writable one dies.
#
# A SEPARATE FILE from converge.prom, which run-scheduled.sh owns. The two say
# different things and have different lifetimes: run-scheduled.sh records
# whether the JOB ran, this records what the HOST is running. The second
# survives being meaningful even when the first says the job failed — a
# convergence that refused to move still knows the revision it refused at.
RECORD=1
if [[ ! -d "${TEXTFILE_DIR}" ]]; then
  RECORD=0
  warn "no textfile directory at ${TEXTFILE_DIR} — converging without recording what is deployed"
  warn "on a deployment host this means the timers were never installed: make install-timers (PROFILE=sensitive on trinity)"
elif [[ ! -w "${TEXTFILE_DIR}" ]]; then
  die "${TEXTFILE_DIR} is not writable by $(id -un).
The host would converge and nothing would record what it converged to, which is
the failure this script exists to prevent. Fix the directory, then re-run:
  sudo install -d -m 0755 -o $(id -un) -g $(id -gn) ${TEXTFILE_DIR}"
fi

# Filled in as the run progresses, written once by record(). Every one has a
# value that is honest before anything has been measured: an unverified
# revision, an unknown lag of -1, and a tree assumed clean until looked at.
REVISION=""
COMMIT_TS=0
BEHIND=-1
DIRTY=0
VERIFIED=0
# 1 when HEAD is not the revision `make up` last applied. 0 until measured,
# which happens right beside HEAD below, before anything can refuse.
UNAPPLIED=0
# What CI said about the fetched tip. -1 until asked, and stays -1 on a run with
# nothing to deploy, because nothing was asked.
CI_TIP=-1
# 1 when this run deployed a commit below a tip still in CI, because that commit
# had passed and the tip had not finished (#1026). 0 on every other path,
# including a dry run that would have: only an applied fallback counts.
CI_FALLBACK=0
# How many commits below the tip the walk may ask CI about. See ci_newest_green.
WALK_CAP="${HOMELAB_CONVERGE_WALK:-10}"
[[ "${WALK_CAP}" =~ ^[0-9]+$ ]] || die "HOMELAB_CONVERGE_WALK must be a count, not '${WALK_CAP}'"
# Stack services started again, and left stopped ("Stopped services" below).
# -1 until measured, and stays -1 when docker cannot be asked.
REVIVED=-1
STOPPED=-1
# 1 when this run had something to apply and left it for after the quiet
# window (HOMELAB_CONVERGE_QUIET). DeployBehind stands down while it is 1.
DEFERRED=0
# 1 while the stack's freeze record exists: a `make up` failed, and nothing is
# applied until a person removes it (ADR-0164). Set by the run that froze it,
# too, so the failure and the freeze are recorded together.
FROZEN=0
# 1 while a code commit on main waits out its hold here (ADR-0207), and the
# time the first one is free, in epoch seconds; 0 when nothing is held.
CODE_HOLD=0
HOLD_UNTIL=0
HOLD_ALL=0

recorded=0
record() {
  local tmp
  ((recorded)) && return 0
  recorded=1
  ((RECORD)) || return 0
  [[ -n "${REVISION}" ]] || return 0

  tmp="${TEXTFILE_DIR}/homelab-deploy.prom.$$"
  cat > "${tmp}" <<EOF
# HELP homelab_deploy_revision_info The commit the deployment checkout is on. Always 1; the revision is the label.
# TYPE homelab_deploy_revision_info gauge
homelab_deploy_revision_info{revision="${REVISION}"} 1
# HELP homelab_deploy_commit_timestamp_seconds Committer time of the checkout's revision; how old the running configuration is while homelab_deploy_unapplied is 0.
# TYPE homelab_deploy_commit_timestamp_seconds gauge
homelab_deploy_commit_timestamp_seconds ${COMMIT_TS}
# HELP homelab_deploy_behind_commits Commits the fetched branch is ahead of the checkout. 0 is at the tip; -1 means the fetch did not complete.
# TYPE homelab_deploy_behind_commits gauge
homelab_deploy_behind_commits ${BEHIND}
# HELP homelab_deploy_tree_dirty 1 when the deployment checkout has uncommitted or untracked changes.
# TYPE homelab_deploy_tree_dirty gauge
homelab_deploy_tree_dirty ${DIRTY}
# HELP homelab_deploy_verified 1 when the checkout's revision carries a good signature from the pinned key; the deployed one's while homelab_deploy_unapplied is 0.
# TYPE homelab_deploy_verified gauge
homelab_deploy_verified ${VERIFIED}
# HELP homelab_deploy_apply_enabled 1 when this host applies what it fetches. 0 is report-only, set by HOMELAB_CONVERGE_APPLY=0.
# TYPE homelab_deploy_apply_enabled gauge
homelab_deploy_apply_enabled ${APPLY_ENABLED}
# HELP homelab_deploy_unapplied 1 when the checkout's HEAD is not the revision make up last applied: it moved without a deploy, or the deploy failed.
# TYPE homelab_deploy_unapplied gauge
homelab_deploy_unapplied ${UNAPPLIED}
# HELP homelab_deploy_tip_ci What CI said about the fetched tip: 1 passed, 0 did not, -1 not asked (nothing to deploy) or not finished.
# TYPE homelab_deploy_tip_ci gauge
homelab_deploy_tip_ci ${CI_TIP}
# HELP homelab_deploy_ci_fallback 1 when this run deployed the newest commit below a tip still in CI that had passed (#1026), so the host moved although it is still behind.
# TYPE homelab_deploy_ci_fallback gauge
homelab_deploy_ci_fallback ${CI_FALLBACK}
# HELP homelab_deploy_services_revived Stack services this run found stopped and started again. -1 when docker could not be asked.
# TYPE homelab_deploy_services_revived gauge
homelab_deploy_services_revived ${REVIVED}
# HELP homelab_deploy_services_stopped Stack services meant to be running that this run left stopped: held, inside the grace period, under a backup, or a dry run. -1 when docker could not be asked.
# TYPE homelab_deploy_services_stopped gauge
homelab_deploy_services_stopped ${STOPPED}
# HELP homelab_deploy_deferred 1 when this run had something to apply and left it until HOMELAB_CONVERGE_QUIET's window ends.
# TYPE homelab_deploy_deferred gauge
homelab_deploy_deferred ${DEFERRED}
# HELP homelab_deploy_frozen 1 while a failed make up has frozen the stack: report-only until make converge-unfreeze (ADR-0164).
# TYPE homelab_deploy_frozen gauge
homelab_deploy_frozen ${FROZEN}
# HELP homelab_deploy_code_hold 1 while code merged to main waits out its hold before this host applies it (ADR-0207).
# TYPE homelab_deploy_code_hold gauge
homelab_deploy_code_hold ${CODE_HOLD}
# HELP homelab_deploy_hold_until_timestamp_seconds When the first held code commit is free to apply; 0 when nothing is held.
# TYPE homelab_deploy_hold_until_timestamp_seconds gauge
homelab_deploy_hold_until_timestamp_seconds ${HOLD_UNTIL}
# HELP homelab_deploy_hold_minutes The hold on code this host is configured with, in minutes (HOMELAB_CONVERGE_HOLD_MINUTES, ADR-0207). 0 is the hold turned off.
# TYPE homelab_deploy_hold_minutes gauge
homelab_deploy_hold_minutes ${HOLD_MINUTES}
EOF
  chmod 0644 "${tmp}"
  mv -f "${tmp}" "${PROM}"

  # One structured line for the journal, which Alloy already ships to Loki with
  # a `unit` label — findable with LogQL without parsing anything above it.
  printf 'homelab-deploy revision=%s behind=%s dirty=%s verified=%s apply=%s unapplied=%s tip_ci=%s ci_fallback=%s revived=%s stopped=%s deferred=%s frozen=%s code_hold=%s hold_until=%s hold_minutes=%s\n' \
    "${REVISION}" "${BEHIND}" "${DIRTY}" "${VERIFIED}" "${APPLY_ENABLED}" "${UNAPPLIED}" "${CI_TIP}" "${CI_FALLBACK}" "${REVIVED}" "${STOPPED}" "${DEFERRED}" "${FROZEN}" "${CODE_HOLD}" "${HOLD_UNTIL}" "${HOLD_MINUTES}"
}
trap record EXIT

# ---------------------------------------------------------------------------
# Preconditions
# ---------------------------------------------------------------------------
[[ "${REPO_ROOT}" == "${DEPLOY_ROOT}" ]] \
  || die "refusing to converge ${REPO_ROOT}
The stack runs from ${DEPLOY_ROOT}, and \`make up\` here would render into a
.rendered/ directory that no container mounts — so this would report success
and change nothing. Run it from the deployment checkout."

cd "${DEPLOY_ROOT}"

command -v git >/dev/null 2>&1 || die "git is not installed"

# ---------------------------------------------------------------------------
# One deploy at a time
# ---------------------------------------------------------------------------
#
# Held from here to exit, so a hand `make up` cannot recreate containers under
# this run, and this run cannot fast-forward the checkout under a hand deploy.
# On 2026-10-07 the two met eighteen seconds apart and one failed halfway on a
# container-name conflict (scripts/deploy-lock.sh has the incident). The
# `make up` below runs straight through, because this process exported that it
# holds the lock.
#
# A deploy still holding it after HOMELAB_CONVERGE_LOCK_WAIT seconds is left
# alone: exit 0, a line in the journal, and the next hourly run asks again. Not
# a failure, because a deploy in progress is not a fault. Not a long wait
# either, because a timer blocked for most of its hour helps nobody.
CONVERGE_LOCK_WAIT="${HOMELAB_CONVERGE_LOCK_WAIT:-600}"
[[ "${CONVERGE_LOCK_WAIT}" =~ ^[0-9]+$ ]] \
  || die "HOMELAB_CONVERGE_LOCK_WAIT must be seconds, not '${CONVERGE_LOCK_WAIT}'"
# shellcheck source=deploy-lock.sh
source ./scripts/deploy-lock.sh
DEPLOY_LOCK_CMD="converge.sh --stack ${DEPLOY_STACK}"
lock_rc=0
deploy_lock_acquire "${DEPLOY_STACK}" "${CONVERGE_LOCK_WAIT}" || lock_rc=$?
if ((lock_rc == 75)); then
  warn "another deploy of ${DEPLOY_STACK} still held the deploy lock after ${CONVERGE_LOCK_WAIT}s — not converging over it; the next run asks again"
  exit 0
fi
((lock_rc == 0)) || die "could not take the deploy lock (exit ${lock_rc})"

# Read before any check about the STATE of this checkout — the branch it is on,
# whether it is clean, what it can fetch — so that every one of those refusals
# still records what the host is running. A refusal that leaves yesterday's
# metric in place is a refusal that reads as a healthy deployment.
#
# Four guards do run earlier and can exit before this line, and all four are
# cases where recording nothing is the correct outcome rather than a gap:
#
#   - an unwritable TEXTFILE_DIR, where recording is impossible by definition
#     and dying is the point;
#   - REPO_ROOT != DEPLOY_ROOT, where HEAD belongs to some other checkout, and
#     writing its revision as "what is deployed" would be an actively false
#     statement about the host rather than a missing one;
#   - git absent, where there is no revision to read;
#   - the deploy lock still held by another deploy, which may be moving HEAD
#     or recreating containers at that moment, so anything read here would
#     describe a deploy in progress. If that deploy is converge, it records for
#     itself; if it is a hand `make up`, the next run here records.
#
# Configuration refusals run earlier too and are not among the four: a bad
# argument, a stack nothing converges, a malformed HOMELAB_CONVERGE_QUIET,
# HOMELAB_CONVERGE_HOLD_MINUTES, HOMELAB_CONVERGE_WALK or
# HOMELAB_CONVERGE_LOCK_WAIT, and a lock that could not be taken at all. Those
# exit non-zero with nothing recorded, so a typo in /etc/default/homelab-timers
# leaves the last homelab-deploy.prom in place; ScheduledJobFailed is what
# reports it.
#
# So the claim is narrower than "before anything that can fail", and stating it
# loosely was wrong: a maintainer reading the loose version would think the
# earlier guards were an oversight to fix.
REVISION="$(git rev-parse --short=12 HEAD)"
COMMIT_TS="$(git log -1 --format=%ct HEAD)"

# What the last finished `make up` applied, beside where HEAD is. Empty when no
# deploy has recorded one — the first run after this check shipped, or a fresh
# clone — and that counts as unapplied: one redeploy of what is already running
# is cheap, and assuming a deploy that may never have happened is the bug.
APPLIED="$(./scripts/record-applied.sh --read "${DEPLOY_STACK}" 2>/dev/null || true)"
[[ "${APPLIED}" == "$(git rev-parse HEAD)" ]] || UNAPPLIED=1

# ---------------------------------------------------------------------------
# Stopped services
# ---------------------------------------------------------------------------
#
# A service the stack says should be running, and is not, is started again
# (ADR-0087). On 2026-10-07 at 05:34 a scratch test elsewhere on this host ran
# `docker kill` by image and took the production `alloy` with it. `unless-stopped`
# does not restart a container after a user stop or kill, and this script did
# nothing at a tip it had already applied, so it stayed down until a person
# started it 47 minutes later. The 06:26 run was on the CI-wait path, not the
# no-op one, which is why this runs on EVERY path, before anything can refuse.
#
# `docker start`, not `make up`. It starts the container with the config it was
# created with — what was last applied — so it needs nothing from the checkout
# and is as safe on a dirty tree or a red tip as on a clean one. Deploying is
# still only ever `make up`, below.
#
# WHAT COUNTS. Containers of THIS checkout's stack (the compose working
# directory under DEPLOY_ROOT, so no worktree's or scratch project's), not
# one-off `compose run`s, whose service compose counts as active — so a
# profile-gated helper such as the `capture` renderer is never started, while
# trinity's `ml`, switched on by COMPOSE_PROFILES in its .env, is — whose
# restart policy says they are meant to run (unless-stopped or always: a
# one-shot that finished is not stopped), and that are exited or dead.
#
# A MEASUREMENT THAT FAILED IS NOT ZERO. If compose, `docker ps` or `docker
# inspect` fails, both gauges stay -1 and nothing is started, rather than
# recording "nothing stopped" from an answer that never came.
#
# WHAT IS LEFT ALONE, because a person or a job stopped it on purpose:
#   - one stopped under REVIVE_GRACE ago. The runbooks' deliberate stops — the
#     alert-path check's `docker stop alertmanager`, AdGuard's ten minutes —
#     are inside half an hour.
#   - one named in the hold file, for a longer deliberate stop. One service per
#     line, `*` for all, `#` comments; `rm` it to let them be started again.
#     homelab_deploy_services_stopped keeps counting what it holds, so a hold
#     that was forgotten fires DeployServicesStopped rather than hiding.
#   - all of them while backup-volumes.sh holds its lock: a hand-run backup
#     stops the services that own the volumes it is copying, and one started
#     mid-copy turns the archive into a copy of a live store. So the starts
#     happen UNDER that lock, taken without waiting and held until the last
#     one returns — a probe-and-release would leave a backup free to begin in
#     between. A hand backup that tries in those seconds is refused by its own
#     `flock -n` and can be run again. Timer-run backups already share this
#     unit's `backups` lock and cannot overlap at all. No flock, no starts.
REVIVE_GRACE="${HOMELAB_CONVERGE_REVIVE_GRACE:-1800}"
[[ "${REVIVE_GRACE}" =~ ^[0-9]+$ ]] || die "HOMELAB_CONVERGE_REVIVE_GRACE must be seconds, not '${REVIVE_GRACE}'"
HOLD_FILE="$(git rev-parse --path-format=absolute --git-path "homelab-hold-${DEPLOY_STACK}")"
FREEZE_FILE="$(git rev-parse --path-format=absolute --git-path "homelab-freeze-${DEPLOY_STACK}")"
FREEZE_LOG="${FREEZE_FILE}.log"
SEEN_FILE="$(git rev-parse --path-format=absolute --git-path "homelab-seen-${DEPLOY_STACK}")"
RELEASE_FILE="$(git rev-parse --path-format=absolute --git-path "homelab-release-${DEPLOY_STACK}")"
BACKUP_LOCK="${DEPLOY_ROOT}/backups/volumes/.lock"

held() {
  [[ -f "${HOLD_FILE}" ]] || return 1
  sed 's/#.*//; s/[[:space:]]//g' "${HOLD_FILE}" | grep -xF -e '*' -e "$1" >/dev/null
}

revive_stopped() {
  local name status policy finished service age now active ps_out inspect_out lock_fd
  local stopped=0
  local -a ids=() start=()
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    warn "docker cannot be asked from here — not checking for stopped services"
    return 0
  fi
  if ! active="$(docker compose -f "${DEPLOY_ROOT}/stacks/${DEPLOY_STACK}/compose.yaml" config --services 2>/dev/null)"; then
    warn "docker compose could not read stacks/${DEPLOY_STACK}/compose.yaml — not checking for stopped services"
    return 0
  fi
  if ! ps_out="$(docker ps -aq \
      --filter "label=com.docker.compose.project.working_dir=${DEPLOY_ROOT}/stacks/${DEPLOY_STACK}" \
      --filter "label=com.docker.compose.oneoff=False")"; then
    warn "docker ps failed — not checking for stopped services"
    return 0
  fi
  if [[ -n "${ps_out}" ]]; then
    mapfile -t ids <<<"${ps_out}"
    if ! inspect_out="$(docker inspect --format \
        '{{.Name}}|{{.State.Status}}|{{.HostConfig.RestartPolicy.Name}}|{{.State.FinishedAt}}|{{index .Config.Labels "com.docker.compose.service"}}' \
        "${ids[@]}")"; then
      warn "docker inspect failed — not checking for stopped services"
      return 0
    fi
    now="$(date +%s)"
    while IFS='|' read -r name status policy finished service; do
      name="${name#/}"
      case "${status}" in exited|dead) ;; *) continue ;; esac
      case "${policy}" in unless-stopped|always) ;; *) continue ;; esac
      grep -qxF -- "${service}" <<<"${active}" || continue
      stopped=$((stopped + 1))
      age=$(( now - $(date -d "${finished}" +%s 2>/dev/null || echo "${now}") ))
      if held "${service}"; then
        warn "${name} is stopped and held by ${HOLD_FILE} — leaving it"
      elif ((age < REVIVE_GRACE)); then
        warn "${name} stopped $((age / 60))m ago — leaving it until it has been down $((REVIVE_GRACE / 60))m"
      else
        start+=("${name}")
      fi
    done <<<"${inspect_out}"
  fi
  # Measured: from here the gauges are real numbers.
  REVIVED=0
  STOPPED="${stopped}"

  ((${#start[@]})) || return 0
  if ((DRY_RUN)); then
    warn "dry run — would start ${start[*]}"
    return 0
  fi
  if ! command -v flock >/dev/null 2>&1; then
    warn "no flock here, so a backup cannot be ruled out — not starting ${start[*]}"
    return 0
  fi
  mkdir -p "${BACKUP_LOCK%/*}"
  exec {lock_fd}>>"${BACKUP_LOCK}"
  if ! flock -n "${lock_fd}"; then
    exec {lock_fd}>&-
    warn "a backup holds ${BACKUP_LOCK} — not starting ${start[*]} under it; the next run asks again"
    return 0
  fi
  for name in "${start[@]}"; do
    if docker start "${name}" >/dev/null; then
      REVIVED=$((REVIVED + 1))
      STOPPED=$((STOPPED - 1))
      warn "started ${name}, which was stopped and should not have been — find out what stopped it"
    else
      warn "could not start ${name} — docker logs ${name}"
    fi
  done
  exec {lock_fd}>&-
}

revive_stopped

# ---------------------------------------------------------------------------
# Frozen
# ---------------------------------------------------------------------------
#
# After the revival on purpose: a frozen stack still has its stopped services
# started and its hold file honoured. Before everything that applies, and
# folded into DRY_RUN as report-only mode is, so there is one way to not
# apply. Everything below still runs and records: the fetch, the signature,
# CI, and how far behind the host now is.
# --unfreeze is a person saying the cause is fixed: show what was frozen, clear
# it, and carry on as an ordinary run. A failure in that run freezes it again.
#
# Not in a dry run or report-only mode: those apply nothing, so clearing the
# freeze there would leave the next ordinary run free to retry the failed
# deploy with nobody having asked for it. They say what they would clear.
# --freeze is the owner's stop for code they did not merge (ADR-0207): the
# same record a failed deploy writes, so the same alert, the same report-only
# runs and the same --unfreeze. An existing freeze is kept, not overwritten.
if [[ -n "${FREEZE_REASON}" ]]; then
  if [[ -f "${FREEZE_FILE}" ]]; then
    info "${DEPLOY_STACK} is already frozen; the record stays as it is"
  elif ((DRY_ASKED)); then
    info "dry run — would freeze ${DEPLOY_STACK}: ${FREEZE_REASON}"
  else
    write_freeze "frozen by hand by $(who_asked): ${FREEZE_REASON}"
    info "froze ${DEPLOY_STACK}: nothing applies until: $(hand_command unfreeze)"
  fi
fi
if ((UNFREEZE)); then
  if [[ -f "${FREEZE_FILE}" ]] && ((DRY_RUN)); then
    info "would unfreeze ${DEPLOY_STACK}, but this run applies nothing, so the record stays:"
    grep -v '^#' "${FREEZE_FILE}" | sed 's/^/     /' >&2 || :
  elif [[ -f "${FREEZE_FILE}" ]]; then
    info "unfreezing ${DEPLOY_STACK}:"
    grep -v '^#' "${FREEZE_FILE}" | sed 's/^/     /' >&2 || :
    rm -f -- "${FREEZE_FILE}"
  else
    info "${DEPLOY_STACK} was not frozen"
  fi
fi
if [[ -f "${FREEZE_FILE}" ]]; then
  FROZEN=1
  DRY_RUN=1
  warn "${DEPLOY_STACK} is frozen, so this run applies nothing (the reason line says why):"
  grep -v '^#' "${FREEZE_FILE}" | sed 's/^/     /' >&2 || :
  warn "fix it forward on ${BRANCH}, then: $(hand_command unfreeze)"
fi

# ---------------------------------------------------------------------------
# Signature
# ---------------------------------------------------------------------------
#
# Defined here and applied to HEAD immediately, so homelab_deploy_verified is a
# claim about the revision the host IS RUNNING on every exit path — including
# the paths that give up before fetching anything. Evaluating it only alongside
# the fetched tip would make the metric mean "the last thing we were offered",
# which is a different and much less useful sentence.
verify_commit() {
  local ref="$1" sig fpr
  sig="$(git log -1 --format='%G?' "${ref}")"
  fpr="$(git log -1 --format='%GF' "${ref}")"
  [[ "${fpr}" == "${SIGNING_FPR}" ]] || return 1
  # G is a good signature from a key marked trusted; U is a good signature from
  # a key that is not. Both are accepted, because ownertrust is a statement
  # about a local keyring and the fingerprint above is the actual assertion —
  # requiring G would mean every host had to run `gpg --lsign-key` as well as
  # import, for no additional guarantee.
  [[ "${sig}" == "G" || "${sig}" == "U" ]] || return 1
  return 0
}

verify_commit HEAD && VERIFIED=1

current_branch="$(git symbolic-ref --quiet --short HEAD || true)"
[[ "${current_branch}" == "${BRANCH}" ]] \
  || die "the deployment checkout is on '${current_branch:-a detached HEAD}', not ${BRANCH}.
Convergence only ever fast-forwards ${BRANCH}. Someone left this checkout
somewhere else; put it back deliberately rather than letting a timer do it:
  git -C ${DEPLOY_ROOT} switch ${BRANCH}"

# `origin` is not used for anything — the fetch names its own URL — but a
# checkout whose origin has been repointed is worth saying out loud, because it
# means someone has been editing the deployment host's git config.
origin_url="$(git remote get-url origin 2>/dev/null || true)"
case "${origin_url}" in
  "${CANONICAL_URL}"|git@github.com:Gerrrt/HomeLab.git|https://github.com/Gerrrt/HomeLab) ;;
  "") warn "no 'origin' remote configured — fetching ${CANONICAL_URL} regardless" ;;
  *)  warn "origin is ${origin_url}, which is not the canonical repository.
    Nothing here reads it — the fetch below names ${CANONICAL_URL} explicitly —
    but somebody changed it, and that is worth knowing." ;;
esac

# ---------------------------------------------------------------------------
# Drift: has anything on the host diverged from what is committed?
# ---------------------------------------------------------------------------
#
# --porcelain skips ignored files, which is exactly right: .rendered/, .env,
# certificates/ and backups/ are all gitignored, all written by the deploy
# itself, and none of them is drift. What is left is a tracked file someone
# edited in place, or an untracked file someone dropped in the tree — both of
# which are the thing #99 says goes unnoticed until a deploy destroys it.
dirty_files="$(git status --porcelain --untracked-files=normal)"
if [[ -n "${dirty_files}" ]]; then
  DIRTY=1
  printf '%s\n' "${dirty_files}" >&2
  die "the deployment checkout has uncommitted changes (above).

Converging would overwrite them, which is exactly the silent loss #99 is about,
so this stops instead and will keep stopping — DeployDrifted and
ScheduledJobFailed will both be firing — until a human decides which it is:

  keep it     git -C ${DEPLOY_ROOT} diff            # then commit it, on a branch, via a pull request
  drop it     git -C ${DEPLOY_ROOT} checkout -- .   # and remove any untracked files it listed

There is no --force. Choosing is the whole point."
fi

# ---------------------------------------------------------------------------
# Fetch
# ---------------------------------------------------------------------------
info "fetching ${BRANCH} from ${FETCH_URL}"
# --no-tags because nothing here reads a tag and a tag is another thing that can
# move. No --depth: a shallow fetch has no merge base, so the fast-forward
# assertion and the behind-count below would both be unanswerable.
git fetch --quiet --no-tags "${FETCH_URL}" "${BRANCH}" \
  || die "could not fetch ${BRANCH} from ${FETCH_URL}.
The host stays on ${REVISION}, which is the correct outcome of not knowing what
${BRANCH} says. If this persists, DeployBehind will not fire — nothing was
learned about how far behind the host is — but ScheduledJobFailed will."

TARGET="$(git rev-parse FETCH_HEAD)"
# The tip as fetched. TARGET becomes an older commit if the tip is still in CI
# and a newer one below it has passed (#1026); TIP stays what main says.
TIP="${TARGET}"
fell_back=0
BEHIND="$(git rev-list --count "HEAD..${TARGET}")"

# ---------------------------------------------------------------------------
# Verify the tip before it becomes the deployed revision
# ---------------------------------------------------------------------------
target_verified=0
verify_commit "${TARGET}" && target_verified=1

if ((target_verified == 0)); then
  # Distinguish the two reasons, because they need different responses: a
  # missing key is a setup step nobody did, and a missing signature is a commit
  # that did not come through a pull request.
  detail="signature: $(git log -1 --format='%G?' "${TARGET}"), key: $(git log -1 --format='%GK' "${TARGET}" || true)"
  if ! gpg --batch --list-keys "${SIGNING_FPR}" >/dev/null 2>&1; then
    hint="The signing key is not in $(id -un)'s keyring on this host, so nothing
CAN verify. Import it once — docs/runbooks/converge-the-host.md:
  curl -fsSL https://github.com/web-flow.gpg | gpg --import
Then confirm the fingerprint it printed is ${SIGNING_FPR}."
  else
    hint="The key is present and this commit did not verify against it, which
means ${BRANCH} moved by something other than a GitHub merge — a direct push, or
a tip served by something that is not GitHub. Look at it before deploying it:
  git -C ${DEPLOY_ROOT} log --show-signature -1 ${TARGET}"
  fi

  if ((ALLOW_UNSIGNED)); then
    warn "${TARGET} did not verify (${detail}) — continuing because --allow-unsigned was passed"
  else
    die "${TARGET} did not verify (${detail}).

${hint}

The host stays on ${REVISION}. To deploy it anyway, deliberately and by hand:
  ${DEPLOY_ROOT}/scripts/converge.sh --stack ${DEPLOY_STACK} --allow-unsigned"
  fi
fi

# ---------------------------------------------------------------------------
# Release, and the hold on code (ADR-0207)
# ---------------------------------------------------------------------------
#
# --release is the owner, in a shell on this host, saying they have read what
# is waiting. It covers main's tip as fetched by this run and nothing merged
# after it, so a merge that lands a minute later still waits its own hold.
# What it releases is listed, and who asked goes in the record and the journal.
if ((RELEASE)); then
  ((target_verified)) || die "not releasing ${TARGET}: it did not verify"
  info "releasing what ${BRANCH} holds up to $(git rev-parse --short=12 "${TIP}"):"
  git --no-pager log --first-parent --oneline --no-decorate "HEAD..${TIP}" | sed 's/^/     /' >&2
  if ((DRY_ASKED)); then
    info "dry run — the release is not recorded"
  else
    {
      printf '# Released by hand from the hold on code (ADR-0207).\n'
      printf 'revision=%s\n' "${TIP}"
      printf 'at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      printf 'by=%s\n' "$(who_asked)"
    } > "${RELEASE_FILE}.$$"
    mv -f "${RELEASE_FILE}.$$" "${RELEASE_FILE}"
    info "homelab-deploy release revision=${TIP} by=$(who_asked)"
  fi
fi

# What is running is the base the clock and the walk start from: the applied
# revision when it is below the tip, HEAD when nothing usable is on record.
hold_base="$(git rev-parse HEAD)"
if [[ -n "${APPLIED}" ]] && git merge-base --is-ancestor "${APPLIED}" "${TIP}" 2>/dev/null; then
  hold_base="${APPLIED}"
fi
note_seen "${hold_base}" "${TIP}"
hold_select "${hold_base}"

# ---------------------------------------------------------------------------
# Ask whether the tip passed CI (#833)
# ---------------------------------------------------------------------------
#
# Only when there is something to deploy. The no-op path stays one fetch and no
# API call, which is what keeps the hourly cadence free.
if [[ "${TARGET}" != "$(git rev-parse HEAD)" ]] || ((UNAPPLIED)); then
  tip_age=$(( $(date +%s) - $(git log -1 --format=%ct "${TARGET}") ))
  if ci_summary="$(ci_fetch "${TARGET}" | ci_summarise 2>/dev/null)" && [[ -n "${ci_summary}" ]]; then
    ci_api_ok=1
  else
    ci_api_ok=0
    ci_summary=""
  fi
  verdict="$(printf '%s' "${ci_summary}" | ci_verdict "${tip_age}" "${ci_api_ok}")"
  [[ -n "${ci_summary}" ]] && printf '%s\n' "${ci_summary}" | sed 's/^/     /; s/\t/  /g' >&2

  case "${verdict}" in
    green)
      CI_TIP=1
      info "CI passed on $(git rev-parse --short=12 "${TARGET}")" ;;
    wait)
      CI_TIP=-1
      if ((ci_api_ok == 0)); then
        # Not "not finished": GitHub did not answer. The likeliest cause is the
        # anonymous limit, and walking would only spend more of it.
        warn "could not ask CI about $(git rev-parse --short=12 "${TARGET}") — staying on ${REVISION}, and not walking below it; the next run asks again"
        exit 0
      fi
      warn "CI has not finished with $(git rev-parse --short=12 "${TARGET}") — looking below it for the newest commit that passed (#1026)"
      if fallback="$(ci_newest_green "${TARGET}" "${WALK_CAP}" "${UNAPPLIED}")"; then
        # Deploy that one instead. It verified inside the walk, and everything
        # below — the fast-forward check, the dry run, make up — now applies to
        # it exactly as it would have to the tip. TIP keeps the tip, so BEHIND
        # can say how far the host still is from it afterwards.
        TARGET="${fallback}"
        target_verified=1
        fell_back=1
        info "CI passed on $(git rev-parse --short=12 "${TARGET}"), $(git rev-list --count "${TARGET}..${TIP}") commit(s) below the tip — deploying that"
      else
        warn "nothing between ${REVISION} and the tip has passed CI yet — staying on ${REVISION}; the next run asks again"
        exit 0
      fi ;;
    red)
      CI_TIP=0
      if ((ALLOW_RED)); then
        warn "CI did not pass on ${TARGET} — continuing because --allow-red was passed"
      else
        die "CI did not pass on ${TARGET} (above).

The ruleset should have stopped this merging; that it reached ${BRANCH} at all is
worth reading .github/rulesets/main.json and the merge's checks for. The host
stays on ${REVISION}. To deploy it anyway, deliberately and by hand:
  ${DEPLOY_ROOT}/scripts/converge.sh --stack ${DEPLOY_STACK} --allow-red"
      fi ;;
    *)
      die "ci_verdict said '${verdict}', which is none of green, wait or red" ;;
  esac
fi

# ---------------------------------------------------------------------------
# Converge
# ---------------------------------------------------------------------------
if [[ "${TARGET}" == "$(git rev-parse HEAD)" ]]; then
  # 0 at the tip. Below it, this is the walk choosing HEAD to re-apply.
  BEHIND="$(git rev-list --count "HEAD..${TIP}")"
  if ((UNAPPLIED == 0)); then
    if ((CODE_HOLD)); then
      green "converged — ${REVISION} is as far as the hold on code lets this host go"
      exit 0
    fi
    green "converged — ${REVISION} is ${BRANCH}"
    # Nothing rendered and no running container touched. This is the path an
    # hourly cadence spends almost all of its time on.
    exit 0
  fi
  # At the tip and never deployed from it — the 2026-10-01 shape. Not a
  # fast-forward, so nothing to verify beyond what was verified above; just
  # the deploy that the move skipped.
  warn "the checkout is at ${REVISION}, but make up last applied ${APPLIED:-nothing on record}"
  if ((DRY_RUN)); then
    warn "dry run — not applying"
    exit 0
  fi
  if ((HOLD_ALL)); then
    warn "${REVISION} holds code still in its hold — leaving it unapplied until then"
    exit 0
  fi
  if in_quiet; then
    DEFERRED=1
    warn "inside the quiet window ${QUIET} — leaving ${REVISION} unapplied until it ends"
    exit 0
  fi
  info "applying ${REVISION}"
  deploy_or_freeze
  UNAPPLIED=0
  CI_FALLBACK="${fell_back}"
  if ((CI_FALLBACK)); then
    green "converged — ${REVISION}, ${BEHIND} commit(s) below a tip still in CI, is now deployed"
  else
    green "converged — ${REVISION} is ${BRANCH}, and now deployed"
  fi
  exit 0
fi

# Fast-forward only. A non-fast-forward means `main` was rewritten or this
# checkout has commits of its own, and quietly resolving either one is how a
# deployment host ends up running something no branch points at.
git merge-base --is-ancestor HEAD "${TARGET}" \
  || die "${TARGET} is not a fast-forward from ${REVISION}.
Either ${BRANCH} was rewritten, or this checkout has local commits. Both need a
human — a timer that resolves this is a timer that can roll the host backwards
onto a revision someone deliberately replaced.
  git -C ${DEPLOY_ROOT} log --oneline ${REVISION}..${TARGET}
  git -C ${DEPLOY_ROOT} log --oneline ${TARGET}..${REVISION}"

info "$(git rev-list --count "HEAD..${TARGET}") commit(s) to apply — ${REVISION} to $(git rev-parse --short=12 "${TARGET}")"
git --no-pager log --oneline --no-decorate "HEAD..${TARGET}" | sed 's/^/     /' >&2

if ((DRY_RUN)); then
  # REVISION, COMMIT_TS and VERIFIED still describe HEAD, which is still what is
  # deployed — the whole point of not applying. Only BEHIND changed, and it is
  # the number that says so.
  warn "dry run — not applying"
  exit 0
fi

# Decided before the merge, so a deferred run leaves the checkout where it is
# and every gauge still describes what is running.
skip_deploy=0
if ((UNAPPLIED == 0)) && nothing_to_apply "${APPLIED}" "${TARGET}"; then
  skip_deploy=1
elif in_quiet; then
  DEFERRED=1
  warn "inside the quiet window ${QUIET} — staying on ${REVISION}; the first run after it applies $(git rev-parse --short=12 "${TARGET}")"
  exit 0
fi

git merge --ff-only --quiet "${TARGET}"
REVISION="$(git rev-parse --short=12 HEAD)"
COMMIT_TS="$(git log -1 --format=%ct HEAD)"
# 0 at the tip. After a fallback, the commits still above what was deployed,
# which DeployBehind leaves alone while homelab_deploy_ci_fallback says the
# host is moving.
BEHIND="$(git rev-list --count "HEAD..${TIP}")"
VERIFIED="${target_verified}"
# Moved and not yet deployed. If `make up` fails below, set -e exits with this
# still 1, and the record says the checkout is ahead of what is running.
UNAPPLIED=1

# `make up` and not a narrower command, on purpose. It renders the config,
# recreates whatever compose says changed, and runs reload-config.sh for the
# services that read their config once at startup — and it is what every runbook
# already tells a human to type, so there is exactly one deployment path and it
# is exercised both ways.
if ((skip_deploy)); then
  ./scripts/record-applied.sh "${DEPLOY_STACK}"
  UNAPPLIED=0
  CI_FALLBACK="${fell_back}"
  green "converged to ${REVISION} — nothing make up reads changed since ${APPLIED:0:12}, so nothing was redeployed"
  exit 0
fi

info "applying ${REVISION}"
deploy_or_freeze
UNAPPLIED=0
# Only now, after make up applied it. A dry run, report-only mode or a failed
# make up deployed nothing, and must leave DeployBehind free to say so.
CI_FALLBACK="${fell_back}"

if ((CI_FALLBACK)); then
  green "converged to ${REVISION}, ${BEHIND} commit(s) below a tip still in CI; the next run moves on from here"
elif ((CODE_HOLD)); then
  green "converged to ${REVISION}; ${BEHIND} commit(s) above it wait for the hold on code"
else
  green "converged to ${REVISION}"
fi
