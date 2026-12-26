#!/usr/bin/env python3
"""Report the pins no Dependabot ecosystem reads, when upstream has moved on.

Dependabot bumps compose images, pip requirements, GitHub Actions and, since
#848, the OpenTofu provider. These pins are left that it has no ecosystem for:

  * the Packer plugin in packer/versions.pkr.hcl (ADR-0074);
  * the ansible-galaxy collections in ansible/requirements.yml (ADR-0077);
  * the Alpine and Gentoo cloud images in scripts/import-cloud-template.sh
    (ADR-0090), each a file name and a SHA-256;
  * the SOC agents: the two MSIs in ansible/roles/soc_agents/defaults/main.yml
    and garuda's .deb in stacks/soc/linux-agents.yaml;
  * windows_exporter and Sysmon in ansible/inventory/group_vars/all.yaml;
  * sops in scripts/prepare-bloodhound-guest.sh;
  * Go and age in .github/workflows/ci.yml.

All are exact on purpose, and a bump stays a deliberate edit: microsoft.ad's
promotion modules reboot domain controllers, and a template build on a plugin
nobody read the changelog of is the failure ADR-0074 exists to prevent. What
was missing is anything that SAYS a bump exists. Without it the pins only rot.

So this compares each pin with upstream's newest release and exits 1 when any
is behind. Gentoo builds its image every week, so "behind" there means more
than GENTOO_GRACE older than the newest build, or no longer served: Gentoo
prunes old autobuilds after about six weeks, and a pin that 404s cannot be
rebuilt from at all, which is reported as an error. Alpine keeps its releases, so any newer point release or
image revision counts.

Three are not held to upstream's newest release:

  * An agent is held to its server's tag in stacks/soc/compose.yaml, and fails
    when it DIFFERS, newer or older. The one exception is a 4.x Wazuh agent
    under a 5.x manager, the state between ADR-0233's cutover and the agents'
    own move (ADR-0219 phase 5), which is held to itself. Dependabot moves the servers and cannot
    move the agents. This is weekly and not a pull request gate on purpose:
    the Velociraptor MSI is built by the new server, which deploys from main,
    so a gate would hold the server's bump for an MSI that cannot exist yet.
    scripts/check_image_pins.py does gate the one order that breaks at once, a
    Linux agent newer than its manager.
  * age is held to the package Ubuntu 26.04 ships, because CI tests with the
    age the hosts' apt installs.
  * Go is behind when upstream no longer supports the pinned minor. The pin
    names a minor and setup-go takes its newest patch.

It runs weekly from .github/workflows/digests.yml, where the failing
run is the notification, the same contract as scripts/pin-digests.sh. A fetch
error also exits 1; both want a human, and neither runs on a host timer where
an outage would read as drift.

Stdlib only, apart from the shared PyYAML bootstrap: it runs on a bare runner.

Usage: scripts/check_tool_versions.py
       scripts/check_tool_versions.py --self-test
"""

from __future__ import annotations

import contextlib
import datetime
import io
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
PACKER = REPO / "packer" / "versions.pkr.hcl"
GALAXY = REPO / "ansible" / "requirements.yml"
IMPORT = REPO / "scripts" / "import-cloud-template.sh"
SOC_AGENTS = REPO / "ansible" / "roles" / "soc_agents" / "defaults" / "main.yml"
LINUX_AGENTS = REPO / "stacks" / "soc" / "linux-agents.yaml"
SOC = REPO / "stacks" / "soc" / "compose.yaml"
GROUP_VARS = REPO / "ansible" / "inventory" / "group_vars" / "all.yaml"
BLOODHOUND = REPO / "scripts" / "prepare-bloodhound-guest.sh"
CI = REPO / ".github" / "workflows" / "ci.yml"

WAZUH_MANAGER = "wazuh/wazuh-manager"
VELOCIRAPTOR_SERVER = "ghcr.io/velocidex/velociraptor-server"

# Sysmon has no release feed and one unversioned download. This is the source
# of its page on learn.microsoft.com, whose heading is `# Sysmon v15.31`.
SYSMON_PAGE = "https://raw.githubusercontent.com/MicrosoftDocs/sysinternals/main/sysinternals/downloads/sysmon.md"
SYSMON_HEADING = re.compile(r"^# Sysmon v(\d+(?:\.\d+)+)\s*$", re.MULTILINE)

SOPS_PIN = re.compile(r"^SOPS_VERSION=(\d+(?:\.\d+)+)$", re.MULTILINE)
GO_PIN = re.compile(r"""^\s*go-version:\s*['"]?(\d+(?:\.\d+)+)""", re.MULTILINE)
AGE_PIN = re.compile(r"\bfilippo\.io/age/cmd/[\w-]+@v(\d+(?:\.\d+)+)")

GO_RELEASES = "https://go.dev/dl/?mode=json"
# resolute is 26.04, what the hosts run. Move it when they move.
UBUNTU_AGE = (
    "https://api.launchpad.net/1.0/ubuntu/+archive/primary?ws.op=getPublishedSources"
    "&source_name=age&exact_match=true&status=Published"
    "&distro_series=https://api.launchpad.net/1.0/ubuntu/resolute"
)

# `source = "github.com/hashicorp/proxmox"` then `version = "= 1.2.4"`, inside
# one block of required_plugins. The plugin's repository is the source's last
# segment with packer-plugin- in front, which is Packer's own naming rule.
PLUGIN = re.compile(
    r'source\s*=\s*"github\.com/(?P<owner>[\w.-]+)/(?P<name>[\w.-]+)"\s*'
    r'version\s*=\s*"=\s*(?P<version>[0-9][\w.-]*)"'
)


# The `url=` line of each distro's case branch in import-cloud-template.sh.
IMAGE_URL = re.compile(r"^\s*(?P<distro>alpine|gentoo)\)\n(?:.*\n)*?\s*url=(?P<url>\S+)$", re.MULTILINE)

# alpine-3.24.2-x86_64-cloudinit-r2.qcow2: the release, then the image's own
# revision, which Alpine bumps when it rebuilds the same release.
ALPINE_IMAGE = re.compile(r"\balpine-(?P<version>\d+\.\d+\.\d+)-x86_64-cloudinit-r(?P<rev>\d+)\.qcow2\b")
ALPINE_CLOUD = "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/cloud/"

# 20261004T164559Z/di-amd64-cloudinit-20261004T164559Z.qcow2, the build's UTC
# start, in the path and the name alike.
GENTOO_IMAGE = re.compile(r"\b(?P<stamp>\d{8}T\d{6}Z)/di-amd64-cloudinit-(?P=stamp)\.qcow2\b")
GENTOO_LATEST = "https://distfiles.gentoo.org/releases/amd64/autobuilds/latest-di-amd64-cloudinit.txt"
GENTOO_GRACE = datetime.timedelta(days=28)


def version_key(v: str) -> tuple[int, ...]:
    return tuple(int(p) for p in re.findall(r"\d+", v.lstrip("v")))


def newer(pinned: str, latest: str) -> bool:
    return version_key(latest) > version_key(pinned)


def differs(pinned: str, want: str) -> bool:
    return version_key(want) != version_key(pinned)


def load(yaml, path: pathlib.Path) -> dict:
    return yaml.safe_load(path.read_text(encoding="utf-8")) or {}


def server_tag(compose: dict, repo: str) -> str:
    """The one tag compose.yaml runs `repo` at."""
    tags = set()
    for svc in (compose.get("services") or {}).values():
        name, _, tag = str((svc or {}).get("image") or "").partition("@")[0].rpartition(":")
        if name == repo:
            tags.add(tag)
    if len(tags) != 1:
        raise ValueError(f"stacks/soc/compose.yaml names {len(tags)} tags of {repo}, not one")
    return tags.pop()


def agent_target(agent: str, repo: str, server: str) -> str:
    """The version `agent` must match under `server`.

    The server's own tag, but for one window: a 4.x Wazuh agent under a 5.x
    manager is where the estate is between ADR-0233's cutover and phase 5 of
    ADR-0219, by design. 5.0 still takes 4.x agents on 1514 and 1515, and the
    agents move in their own change. So for that pair the agent is held to
    itself, and any other gap still DIFFERS.
    """
    if repo == WAZUH_MANAGER and agent.split(".")[0] == "4" and server.split(".")[0] == "5":
        return agent
    return server


def agent_checks(role: dict, linux: dict, compose: dict) -> list[tuple[str, str, object, object]]:
    """The SOC agents, each against the server it reports to."""
    pins = [
        ("Wazuh agent MSI", role.get("soc_agents_wazuh_version"), WAZUH_MANAGER),
        ("Velociraptor client MSI", role.get("soc_agents_velociraptor_version"), VELOCIRAPTOR_SERVER),
        ("Wazuh agent .deb", linux.get("wazuh_agent_deb_version"), WAZUH_MANAGER),
    ]
    return [
        (label, str(v), lambda r=repo, a=str(v): agent_target(a, r, server_tag(compose, r)), differs)
        for label, v, repo in pins
        if v
    ]


def sysmon_version(page: str) -> str:
    m = SYSMON_HEADING.search(page)
    if m is None:
        raise ValueError("Sysmon's page has no `# Sysmon vX.Y` heading")
    return m[1]


def guest_checks(group_vars: dict) -> list[tuple[str, str, object, object]]:
    """What the lab domain's guests install, from group_vars."""
    pins = [
        (
            "windows_exporter",
            group_vars.get("windows_exporter_version"),
            lambda: latest_github("prometheus-community/windows_exporter"),
        ),
        ("Sysmon", group_vars.get("sysmon_version"), lambda: sysmon_version(fetch_text(SYSMON_PAGE))),
    ]
    return [(label, str(v), latest_of, newer) for label, v, latest_of in pins if v]


def sops_pin(text: str) -> str | None:
    m = SOPS_PIN.search(text)
    return m[1] if m else None


def go_pins(text: str) -> list[str]:
    return GO_PIN.findall(text)


def go_supported(releases: list) -> str:
    """The minors go.dev still publishes, newest first: `1.27, 1.26`."""
    minors = {version_key(r["version"])[:2] for r in releases if r["stable"]}
    if not minors:
        raise ValueError("go.dev lists no stable release")
    return ", ".join(".".join(map(str, m)) for m in sorted(minors, reverse=True))


def go_dropped(pinned: str, supported: str) -> bool:
    return version_key(pinned)[:2] not in {version_key(m) for m in supported.split(", ")}


def age_pins(text: str) -> list[str]:
    """The distinct versions age's commands are installed at."""
    return sorted(set(AGE_PIN.findall(text)))


def ubuntu_version(doc: dict) -> str:
    """The newest upstream version apt would install, from Launchpad's answer."""
    versions = [
        # 1:1.2.1-1build1 is epoch 1, upstream 1.2.1, Debian revision 1build1.
        e["source_package_version"].rpartition(":")[2].rpartition("-")[0]
        for e in doc["entries"]
        if e["pocket"] in ("Release", "Updates", "Security")
    ]
    if not versions:
        raise ValueError("Launchpad lists no published package")
    return max(versions, key=version_key)


def ci_checks(text: str) -> list[tuple[str, str, object, object]]:
    """Go and age, from ci.yml."""
    checks = [("Go in ci.yml", v, lambda: go_supported(fetch(GO_RELEASES)), go_dropped) for v in go_pins(text)]
    ages = age_pins(text)

    def age_latest() -> str:
        if len(ages) != 1:
            raise ValueError("age and age-keygen are pinned at different versions")
        return ubuntu_version(fetch(UBUNTU_AGE))

    if ages:
        checks.append(("age in ci.yml", " and ".join(ages), age_latest, differs))
    return checks


def packer_pins(text: str) -> list[tuple[str, str, str]]:
    """(display name, owner/repo, pinned version) per exactly-pinned plugin."""
    return [
        (f"packer plugin {m['owner']}/{m['name']}", f"{m['owner']}/packer-plugin-{m['name']}", m["version"])
        for m in PLUGIN.finditer(text)
    ]


def galaxy_pins(doc: dict) -> list[tuple[str, str]]:
    """(namespace.name, pinned version) per collection."""
    return [(c["name"], str(c["version"])) for c in (doc or {}).get("collections") or []]


def image_pins(text: str) -> dict[str, str]:
    """distro -> pinned URL, from import-cloud-template.sh."""
    return {m["distro"]: m["url"] for m in IMAGE_URL.finditer(text)}


def alpine_label(m: re.Match) -> str:
    return f"{m['version']}-r{m['rev']}"


def newest_alpine(listing: str) -> str:
    """The newest cloudinit image in a directory listing, as 3.24.2-r2."""
    best = max(ALPINE_IMAGE.finditer(listing), key=lambda m: version_key(alpine_label(m)), default=None)
    if best is None:
        raise ValueError("no x86_64 cloudinit image in the listing")
    return alpine_label(best)


def gentoo_stamp(text: str) -> str:
    m = GENTOO_IMAGE.search(text)
    if m is None:
        raise ValueError("no di-amd64-cloudinit build named")
    return m["stamp"]


def gentoo_behind(pinned: str, latest: str) -> bool:
    def parse(stamp: str) -> datetime.datetime:
        return datetime.datetime.strptime(stamp, "%Y%m%dT%H%M%SZ").replace(tzinfo=datetime.UTC)

    return parse(latest) - parse(pinned) > GENTOO_GRACE


def fetch_text(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "homelab-check-tool-versions"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode("utf-8", "replace")


def still_served(url: str) -> bool:
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "homelab-check-tool-versions"})
    try:
        with urllib.request.urlopen(req, timeout=30):
            return True
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return False
        raise


def image_checks(text: str) -> list[tuple[str, str, object, object]]:
    """(label, pinned, latest_of, is_behind) per pinned cloud image."""
    pins = image_pins(text)
    checks = []
    if "alpine" in pins:
        m = ALPINE_IMAGE.search(pins["alpine"])
        if m is None:
            raise ValueError(f"alpine pin is not a cloudinit image name: {pins['alpine']}")
        checks.append(
            (
                "cloud image alpine",
                alpine_label(m),
                lambda: newest_alpine(fetch_text(ALPINE_CLOUD)),
                newer,
            )
        )
    if "gentoo" in pins:
        url = pins["gentoo"]

        def gentoo_latest(url=url) -> str:
            if not still_served(url):
                raise LookupError("the pinned build is no longer served; Gentoo has pruned it")
            return gentoo_stamp(fetch_text(GENTOO_LATEST))

        checks.append(
            (
                "cloud image gentoo",
                gentoo_stamp(url),
                gentoo_latest,
                gentoo_behind,
            )
        )
    return checks


def fetch(url: str) -> dict:
    headers = {"Accept": "application/json", "User-Agent": "homelab-check-tool-versions"}
    token = os.environ.get("GITHUB_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        headers["Authorization"] = f"Bearer {token}"
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as r:
        return json.load(r)


def latest_github(repo: str) -> str:
    # /releases/latest skips drafts and pre-releases by definition.
    return fetch(f"https://api.github.com/repos/{repo}/releases/latest")["tag_name"].lstrip("v")


def latest_galaxy(fqcn: str) -> str:
    ns, name = fqcn.split(".", 1)
    url = f"https://galaxy.ansible.com/api/v3/plugin/ansible/content/published/collections/index/{ns}/{name}/"
    return fetch(url)["highest_version"]["version"]


def pins_missing(counts: dict[str, tuple[int, int]]) -> list[str]:
    """The sources that yielded fewer pins than they hold: the check has stopped checking them."""
    return [source for source, (found, expected) in counts.items() if found < expected]


def report(checks: list) -> int:
    """Ask about each pin, print a line for it, and return the exit code."""
    behind = apart = errors = 0
    for label, pinned, latest_of, is_behind in checks:
        try:
            latest = latest_of()
        except Exception as exc:  # noqa: BLE001 - any failure is reported, not raised
            errors += 1
            print(f"  ERROR  {label} {pinned}: could not find what to compare it with ({exc})")
            continue
        if not is_behind(pinned, latest):
            print(f"  OK     {label} {pinned}")
        elif is_behind is differs:
            apart += 1
            print(f"  DIFFERS {label}: pinned {pinned}, must match {latest}")
        else:
            behind += 1
            print(f"  BEHIND {label}: pinned {pinned}, upstream {latest}")

    if behind or apart or errors:
        print(
            f"\n{behind} pin(s) behind upstream, {apart} not matching what they must, "
            f"{errors} error(s). A bump is a deliberate edit: read the changelog, change "
            f"the pin with any hash or product code beside it, and prove it where the tool "
            f"runs (the comment at each pin says how).",
            file=sys.stderr,
        )
        return 1
    print(f"\n{len(checks)} pin(s) current")
    return 0


def main() -> int:
    yaml = require_yaml()
    packer = [
        (label, pinned, lambda r=repo: latest_github(r), newer)
        for label, repo, pinned in packer_pins(PACKER.read_text(encoding="utf-8"))
    ]
    galaxy = [
        (f"galaxy collection {fqcn}", pinned, lambda f=fqcn: latest_galaxy(f), newer)
        for fqcn, pinned in galaxy_pins(yaml.safe_load(GALAXY.read_text(encoding="utf-8")))
    ]
    images = image_checks(IMPORT.read_text(encoding="utf-8"))
    agents = agent_checks(load(yaml, SOC_AGENTS), load(yaml, LINUX_AGENTS), load(yaml, SOC))
    guests = guest_checks(load(yaml, GROUP_VARS))
    sops = [
        ("sops", pinned, lambda: latest_github("getsops/sops"), newer)
        for pinned in [sops_pin(BLOODHOUND.read_text(encoding="utf-8"))]
        if pinned
    ]
    ci_text = CI.read_text(encoding="utf-8")
    missing = pins_missing(
        {
            "packer/versions.pkr.hcl": (len(packer), 1),
            "ansible/requirements.yml": (len(galaxy), 1),
            "scripts/import-cloud-template.sh": (len(images), 2),
            "ansible/roles/soc_agents/defaults/main.yml or stacks/soc/linux-agents.yaml": (len(agents), 3),
            "ansible/inventory/group_vars/all.yaml": (len(guests), 2),
            "scripts/prepare-bloodhound-guest.sh": (len(sops), 1),
            ".github/workflows/ci.yml (Go)": (len(go_pins(ci_text)), 1),
            ".github/workflows/ci.yml (age)": (len(age_pins(ci_text)), 1),
        }
    )
    if missing:
        print(f"pins missing from {', '.join(missing)} — this check has stopped checking", file=sys.stderr)
        return 1
    return report(packer + galaxy + images + agents + guests + sops + ci_checks(ci_text))


def self_test() -> int:
    yaml = require_yaml()

    def run(checks: list) -> tuple[int, str]:
        """report()'s exit code and the first word it printed."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = report(checks)
        return code, out.getvalue().split()[0]

    def raises(fn) -> bool:
        try:
            fn()
        except ValueError:
            return True
        return False

    def agent_run(agent: str, server: str | None) -> tuple[int, str]:
        services = {"m": {"image": f"{WAZUH_MANAGER}:{server}@sha256:" + "a" * 64}} if server else {}
        return run(agent_checks({"soc_agents_wazuh_version": agent}, {}, {"services": services}))

    two_servers = {
        "services": {n: {"image": f"{WAZUH_MANAGER}:{tag}"} for n, tag in (("a", "4.14.10"), ("b", "4.14.11"))}
    }
    launchpad = {
        "entries": [
            {"pocket": "Release", "source_package_version": "1.2.0-1build1"},
            {"pocket": "Updates", "source_package_version": "1.2.1-1ubuntu0.1"},
            {"pocket": "Proposed", "source_package_version": "1.4.0-1"},
        ]
    }
    proposed = {"entries": [{"pocket": "Proposed", "source_package_version": "1.4.0-1"}]}
    epoch = {"entries": [{"pocket": "Release", "source_package_version": "1:1.2.1-1"}]}
    hcl = """packer {
  required_plugins {
    proxmox = {
      source  = "github.com/hashicorp/proxmox"
      version = "= 1.2.4"
    }
    ranged = {
      source  = "github.com/example/ranged"
      version = ">= 1.0"
    }
  }
}"""
    cases = [
        (
            "the exact plugin pin is read, and its repository named",
            packer_pins(hcl),
            [("packer plugin hashicorp/proxmox", "hashicorp/packer-plugin-proxmox", "1.2.4")],
        ),
        ("the real versions.pkr.hcl yields a pin", bool(packer_pins(PACKER.read_text(encoding="utf-8"))), True),
        (
            "collections are read with their versions",
            galaxy_pins({"collections": [{"name": "microsoft.ad", "version": "1.12.1"}]}),
            [("microsoft.ad", "1.12.1")],
        ),
        ("every source yielding pins is not missing", pins_missing({"a": (1, 1), "b": (2, 2)}), []),
        ("a source that yields nothing is named", pins_missing({"a": (1, 1), "b": (0, 1)}), ["b"]),
        ("one image pin of two is missing", pins_missing({"images": (1, 2)}), ["images"]),
        ("1.10.0 is newer than 1.9.9, not older", version_key("1.10.0") > version_key("1.9.9"), True),
        ("a v prefix does not change the answer", version_key("v1.2.4") == version_key("1.2.4"), True),
        (
            "the real import script yields both image pins",
            sorted(image_pins(IMPORT.read_text(encoding="utf-8"))),
            ["alpine", "gentoo"],
        ),
        (
            "both pinned image names parse",
            [label for label, _, _, _ in image_checks(IMPORT.read_text(encoding="utf-8"))],
            ["cloud image alpine", "cloud image gentoo"],
        ),
        (
            "the newest Alpine cloudinit image is picked, not a tiny, metal or generic one",
            newest_alpine(
                'href="alpine-3.24.2-x86_64-cloudinit-r2.qcow2" href="alpine-3.24.2-x86_64-cloudinit-r10.qcow2" '
                'href="alpine-3.24.3-x86_64-tiny-r0.qcow2" href="alpine-3.24.3-x86_64-cloudinit-metal-r0.qcow2" '
                'href="generic_alpine-3.25.0-x86_64-uefi-cloudinit-r0.qcow2"'
            ),
            "3.24.2-r10",
        ),
        ("an image revision alone is a newer Alpine image", version_key("3.24.2-r3") > version_key("3.24.2-r2"), True),
        (
            "Gentoo's clearsigned latest file names its build",
            gentoo_stamp("# ts=1\n20261011T170000Z/di-amd64-cloudinit-20261011T170000Z.qcow2 1501626368\n"),
            "20261011T170000Z",
        ),
        ("one weekly Gentoo build behind is not stale", gentoo_behind("20261004T164559Z", "20261011T170000Z"), False),
        ("five weekly Gentoo builds behind is stale", gentoo_behind("20261004T164559Z", "20261108T170000Z"), True),
        # The agents, held to their servers in either direction.
        ("an agent level with its server passes", agent_run("4.14.11", "4.14.11"), (0, "OK")),
        ("an agent older than its server fails", agent_run("4.14.10", "4.14.11"), (1, "DIFFERS")),
        ("an agent newer than its server fails", agent_run("4.14.12", "4.14.11"), (1, "DIFFERS")),
        ("a 4.x agent under a 5.x manager passes until phase 5", agent_run("4.14.11", "5.0.0"), (0, "OK")),
        ("a 5.x agent behind its 5.x manager still fails", agent_run("5.0.0", "5.0.1"), (1, "DIFFERS")),
        ("a 3.x agent under a 5.x manager fails", agent_run("3.13.6", "5.0.0"), (1, "DIFFERS")),
        ("a server that is not in compose.yaml fails", agent_run("4.14.11", None), (1, "ERROR")),
        ("two servers at different tags fail", raises(lambda: server_tag(two_servers, WAZUH_MANAGER)), True),
        (
            "a registry port and a digest are not read as the tag",
            server_tag({"services": {"m": {"image": "reg:5000/x/y:1.2.3@sha256:" + "a" * 64}}}, "reg:5000/x/y"),
            "1.2.3",
        ),
        (
            "the real role and stack files yield all three agent pins",
            [label for label, _, _, _ in agent_checks(*(load(yaml, p) for p in (SOC_AGENTS, LINUX_AGENTS, SOC)))],
            ["Wazuh agent MSI", "Velociraptor client MSI", "Wazuh agent .deb"],
        ),
        ("a renamed agent variable yields no pin", agent_checks({}, {}, {}), []),
        # windows_exporter, Sysmon and sops, against their newest release.
        (
            "the real group_vars yields the exporter and Sysmon pins",
            [label for label, _, _, _ in guest_checks(load(yaml, GROUP_VARS))],
            ["windows_exporter", "Sysmon"],
        ),
        ("renamed guest variables yield no pin", guest_checks({}), []),
        ("a windows_exporter behind upstream fails", run([("x", "0.31.8", lambda: "0.32.2", newer)]), (1, "BEHIND")),
        ("a current windows_exporter passes", run([("x", "0.32.2", lambda: "0.32.2", newer)]), (0, "OK")),
        ("Sysmon's page names its version", sysmon_version("---\ntitle: Sysmon\n---\n\n# Sysmon v15.31\n"), "15.31"),
        ("Sysmon behind its page fails", run([("x", "15.22", lambda: "15.31", newer)]), (1, "BEHIND")),
        (
            "a Sysmon page with no version is an error, not a pass",
            run([("x", "15.22", lambda: sysmon_version("# Sysmon\nsee v15.31 notes"), newer)]),
            (1, "ERROR"),
        ),
        ("the real bloodhound script yields a sops pin", bool(sops_pin(BLOODHOUND.read_text(encoding="utf-8"))), True),
        ("the sops pin is read", sops_pin("# SOPS_VERSION=1.0.0\nSOPS_VERSION=3.9.4\nSOPS_SHA256=ab\n"), "3.9.4"),
        ("a script with no sops pin yields none", sops_pin("SOPS_SHA256=ab\n"), None),
        ("a sops behind upstream fails", run([("x", "3.9.4", lambda: "3.13.3", newer)]), (1, "BEHIND")),
        # Go and age, from ci.yml.
        ("the real ci.yml yields a Go pin", len(go_pins(CI.read_text(encoding="utf-8"))), 1),
        ("the real ci.yml yields one age version", len(age_pins(CI.read_text(encoding="utf-8"))), 1),
        ("the Go pin is read", go_pins("        with:\n          go-version: '1.24'\n"), ["1.24"]),
        ("a commented-out Go pin is not", go_pins("  # go-version: '1.24'\n"), []),
        (
            "stable Go releases give the supported minors, newest first",
            go_supported([{"version": "go1.26.12", "stable": True}, {"version": "go1.27.5", "stable": True}]),
            "1.27, 1.26",
        ),
        (
            "a release candidate is not a supported minor",
            go_supported([{"version": "go1.28rc1", "stable": False}, {"version": "go1.27.5", "stable": True}]),
            "1.27",
        ),
        ("no supported Go release is an error", raises(lambda: go_supported([])), True),
        (
            "a Go minor upstream has dropped fails",
            run([("x", "1.24", lambda: "1.27, 1.26", go_dropped)]),
            (1, "BEHIND"),
        ),
        ("the older supported Go minor passes", run([("x", "1.26", lambda: "1.27, 1.26", go_dropped)]), (0, "OK")),
        ("a patch of a supported Go minor passes", go_dropped("1.26.3", "1.27, 1.26"), False),
        ("Go 1.2 is not taken for 1.26", go_dropped("1.2", "1.27, 1.26"), True),
        (
            "age and age-keygen at one version are one pin",
            age_pins("go install filippo.io/age/cmd/age@v1.2.1 filippo.io/age/cmd/age-keygen@v1.2.1"),
            ["1.2.1"],
        ),
        (
            "age and age-keygen apart fail",
            run(ci_checks("go install filippo.io/age/cmd/age@v1.2.1 filippo.io/age/cmd/age-keygen@v1.3.1")),
            (1, "ERROR"),
        ),
        ("Ubuntu's newest age is read without its revision", ubuntu_version(launchpad), "1.2.1"),
        ("a proposed-only age is not what apt installs", raises(lambda: ubuntu_version(proposed)), True),
        ("an epoch is not part of the version", ubuntu_version(epoch), "1.2.1"),
        ("an age unequal to Ubuntu's fails", run([("x", "1.4.0", lambda: "1.2.1", differs)]), (1, "DIFFERS")),
        ("an age equal to Ubuntu's passes", run([("x", "1.2.1", lambda: "1.2.1", differs)]), (0, "OK")),
        ("exactly 28 days behind is not yet stale", gentoo_behind("20261004T164559Z", "20261101T164559Z"), False),
        ("one second over 28 days is stale", gentoo_behind("20261004T164559Z", "20261101T164600Z"), True),
    ]
    failed = 0
    for name, got, want in cases:
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got!r}, expected {want!r})"))
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main())
