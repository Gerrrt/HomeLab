#!/usr/bin/env python3
"""Replay packets through the production Zeek and check what it writes (ADR-0155).

check_detection_config.sh proves local.zeek and the vendored JA4 scripts
PARSE in the pinned image. It cannot see a script that parses and then writes
nothing, or writes the wrong thing: a Zeek release that changes an event's
arguments, or a re-vendor that changes JA4's field order. Every hunt the lab
runs against ssl.log and conn.log in Loki assumes those fields are there and
right.

So this builds a capture, replays it through the pinned image with the
production site policy, and checks the logs against values computed here,
independently of Zeek:

  - ssl.log carries the ClientHello's server name, and its ja4 equals the
    JA4 this file computes from the same hello, per FoxIO's specification
    (ja4() below). Two implementations agreeing is the proof. One
    implementation checked against itself would prove nothing.
  - conn.log marks the lab client as local_orig, which is what
    Site::local_nets in local.zeek is for.

The capture is built in this file from bytes, with no packet library and no
binary committed. Zeek runs with -C, as compose.yaml runs it, so checksums
are left zero.

It proves it can fail: the same replay with an empty ja4 package loaded
must produce an ssl.log the check rejects. If that fixture passes, the check
is blind, and the run fails.

Usage:
  scripts/test_zeek_replay.py              replay and check (needs docker)
  scripts/test_zeek_replay.py --skips-file PATH
                                           the same; a skip (no docker) is
                                           also appended to PATH, the contract
                                           validate.sh and require-no-skip.sh use
  scripts/test_zeek_replay.py --self-test  the JA4 and pcap fixtures, no docker
"""

from __future__ import annotations

import hashlib
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
ZEEK_DIR = REPO / "stacks" / "sensor" / "zeek"
COMPOSE = REPO / "stacks" / "sensor" / "compose.yaml"

GREASE = {0x0A0A + 0x1010 * i for i in range(16)}

# The hello the capture carries. Values are a plausible modern client's; what
# matters is that ja4() and Zeek read the same bytes.
CLIENT = ("10.0.30.50", 49152)  # inside Site::local_nets (ImaginationLAN)
SERVER = ("198.51.100.10", 443)  # TEST-NET-2: documentation space, never real
SNI = "replay.example.org"
HELLO = {
    "ciphers": [0x2A2A, 0x1301, 0x1302, 0x1303, 0xC02B, 0xC02F, 0xC02C, 0xC030, 0xCCA9, 0xCCA8, 0x009C, 0x009D],
    "extensions": [0x3A3A, 0x0000, 0x0017, 0xFF01, 0x000A, 0x000B, 0x0023, 0x0010, 0x000D, 0x002B, 0x002D, 0x0033],
    "alpn": ["h2", "http/1.1"],
    "sigalgs": [0x0403, 0x0804, 0x0401, 0x0503, 0x0805, 0x0501, 0x0806, 0x0601],
    "versions": [0x5A5A, 0x0304, 0x0303],
    "groups": [0x001D, 0x0017, 0x0018],
}


# --------------------------------------------------------------------------
# JA4, from the specification, not from the Zeek scripts
# --------------------------------------------------------------------------


def ja4(hello: dict, sni: bool = True, transport: str = "t") -> str:
    """FoxIO JA4 (TLS client): a_b_c.

    a: transport, highest supported version (GREASE ignored), d/i for SNI,
       two-digit cipher and extension counts (GREASE ignored), and the first
       and last character of the first ALPN value, or 00.
    b: sha256 of the sorted cipher list, 12 hex.
    c: sha256 of the sorted extension list without SNI and ALPN, then "_" and
       the signature algorithms in the order sent, 12 hex.
    """
    versions = [v for v in hello["versions"] if v not in GREASE]
    top = max(versions)
    version = {0x0304: "13", 0x0303: "12", 0x0302: "11", 0x0301: "10"}[top]
    ciphers = [c for c in hello["ciphers"] if c not in GREASE]
    exts = [e for e in hello["extensions"] if e not in GREASE]
    alpn = hello["alpn"][0] if hello["alpn"] else ""
    alpn_part = (alpn[0] + alpn[-1]) if alpn else "00"
    a = f"{transport}{version}{'d' if sni else 'i'}{min(len(ciphers), 99):02d}{min(len(exts), 99):02d}{alpn_part}"

    def h12(text: str) -> str:
        return hashlib.sha256(text.encode()).hexdigest()[:12] if text else "000000000000"

    b = h12(",".join(sorted(f"{c:04x}" for c in ciphers)))
    ext_list = ",".join(sorted(f"{e:04x}" for e in exts if e not in (0x0000, 0x0010)))
    sig = ",".join(f"{s:04x}" for s in hello["sigalgs"])
    c = h12(f"{ext_list}_{sig}" if sig else ext_list)
    return f"{a}_{b}_{c}"


# --------------------------------------------------------------------------
# The capture
# --------------------------------------------------------------------------


def u16(n: int) -> bytes:
    return struct.pack("!H", n)


def vec(data: bytes, width: int) -> bytes:
    return len(data).to_bytes(width, "big") + data


def extension_body(ext: int, hello: dict, sni: str) -> bytes:
    if ext == 0x0000:
        name = sni.encode()
        return vec(b"\x00" + vec(name, 2), 2)
    if ext == 0x000A:
        return vec(b"".join(u16(g) for g in hello["groups"]), 2)
    if ext == 0x000B:
        return vec(b"\x00", 1)
    if ext == 0x000D:
        return vec(b"".join(u16(s) for s in hello["sigalgs"]), 2)
    if ext == 0x0010:
        return vec(b"".join(vec(p.encode(), 1) for p in hello["alpn"]), 2)
    if ext == 0x002B:
        return vec(b"".join(u16(v) for v in hello["versions"]), 1)
    if ext == 0x002D:
        return vec(b"\x01", 1)
    if ext == 0x0033:
        return vec(u16(0x001D) + vec(bytes(range(32)), 2), 2)
    if ext == 0xFF01:
        return b"\x00"
    return b""  # 0x0017, 0x0023 and GREASE carry nothing


def client_hello(hello: dict, sni: str) -> bytes:
    exts = b"".join(u16(e) + vec(extension_body(e, hello, sni), 2) for e in hello["extensions"])
    body = (
        u16(0x0303)
        + bytes(range(32))  # random
        + vec(bytes(range(32, 64)), 1)  # session id
        + vec(b"".join(u16(c) for c in hello["ciphers"]), 2)
        + vec(b"\x00", 1)  # compression: null
        + vec(exts, 2)
    )
    handshake = b"\x01" + vec(body, 3)
    return b"\x16" + u16(0x0301) + vec(handshake, 2)


def ip4(addr: str) -> bytes:
    return bytes(int(o) for o in addr.split("."))


def frame(src: tuple[str, int], dst: tuple[str, int], seq: int, ack: int, flags: int, payload: bytes) -> bytes:
    tcp = struct.pack("!HHIIBBHHH", src[1], dst[1], seq, ack, 5 << 4, flags, 65535, 0, 0)
    ip = struct.pack(
        "!BBHHHBBH4s4s", 0x45, 0, 20 + len(tcp) + len(payload), 1, 0x4000, 64, 6, 0, ip4(src[0]), ip4(dst[0])
    )
    eth = bytes.fromhex("0200000000020200000000010800")
    return eth + ip + tcp + payload


def pcap(hello: dict, sni: str) -> bytes:
    """A whole TLS client connection: handshake, ClientHello, close."""
    syn, ack, psh, fin = 0x02, 0x10, 0x08, 0x01
    data = client_hello(hello, sni)
    c, s = 1000, 5000
    packets = [
        frame(CLIENT, SERVER, c, 0, syn, b""),
        frame(SERVER, CLIENT, s, c + 1, syn | ack, b""),
        frame(CLIENT, SERVER, c + 1, s + 1, ack, b""),
        frame(CLIENT, SERVER, c + 1, s + 1, psh | ack, data),
        frame(SERVER, CLIENT, s + 1, c + 1 + len(data), ack, b""),
        frame(CLIENT, SERVER, c + 1 + len(data), s + 1, fin | ack, b""),
        frame(SERVER, CLIENT, s + 1, c + 2 + len(data), fin | ack, b""),
        frame(CLIENT, SERVER, c + 2 + len(data), s + 2, ack, b""),
    ]
    out = struct.pack("<IHHiIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1)  # LINKTYPE_ETHERNET
    t = 1_764_547_200  # 2025-12-01T00:00:00Z; a fixed time keeps the run reproducible
    for i, p in enumerate(packets):
        out += struct.pack("<IIII", t, i * 1000, len(p), len(p)) + p
    return out


# --------------------------------------------------------------------------
# The replay
# --------------------------------------------------------------------------


def image() -> str:
    out = subprocess.run(
        [str(REPO / "scripts" / "image-for.sh"), "zeek"],
        env={"COMPOSE_FILE": str(COMPOSE), "PATH": "/usr/bin:/bin:/usr/local/bin"},
        capture_output=True,
        text=True,
        check=True,
    )
    return out.stdout.strip()


def replay(img: str, capture: bytes, ja4_dir: pathlib.Path) -> dict[str, list[dict]]:
    """Run the pinned Zeek over the capture; return each log's records."""
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        (work / "in.pcap").write_bytes(capture)
        work.chmod(0o777)
        subprocess.run(
            [
                "docker", "run", "--rm", "--network", "none",
                "-v", f"{ZEEK_DIR / 'local.zeek'}:/zeek/site/local.zeek:ro",
                "-v", f"{ja4_dir}:/zeek/site/ja4:ro",
                "-v", f"{work}:/work",
                "-w", "/work", "--entrypoint", "zeek",
                img, "-C", "-r", "/work/in.pcap", "local", "/zeek/site/local.zeek",
                "Log::default_rotation_interval=0secs",
            ],
            check=True,
            capture_output=True,
            text=True,
        )  # fmt: skip
        logs: dict[str, list[dict]] = {}
        for path in work.glob("*.log"):
            logs[path.stem] = [json.loads(line) for line in path.read_text().splitlines() if line.startswith("{")]
        return logs


def verdict(logs: dict[str, list[dict]], expected_ja4: str) -> list[str]:
    """What is wrong with the logs, or [] when they hold what they should."""
    problems = []
    ssl = [r for r in logs.get("ssl", []) if r.get("id.orig_h") == CLIENT[0]]
    if not ssl:
        problems.append("ssl.log has no record for the replayed connection")
    else:
        rec = ssl[0]
        if rec.get("server_name") != SNI:
            problems.append(f"ssl.log server_name is {rec.get('server_name')!r}, want {SNI!r}")
        if rec.get("ja4") != expected_ja4:
            problems.append(f"ssl.log ja4 is {rec.get('ja4')!r}, want {expected_ja4!r}")
    conn = [r for r in logs.get("conn", []) if r.get("id.orig_h") == CLIENT[0]]
    if not conn:
        problems.append("conn.log has no record for the replayed connection")
    elif conn[0].get("local_orig") is not True:
        problems.append("conn.log does not mark the lab client local_orig (Site::local_nets)")
    return problems


def main(argv: list[str]) -> int:
    if (
        not shutil.which("docker")
        or subprocess.run(["docker", "info"], check=False, capture_output=True).returncode != 0
    ):
        reason = "test_zeek_replay.py: no docker daemon, so no packets were replayed through Zeek"
        print(f"SKIP {reason}")
        if "--skips-file" in argv:
            with open(argv[argv.index("--skips-file") + 1], "a") as f:
                f.write(reason + "\n")
        return 0
    img = image()
    capture = pcap(HELLO, SNI)
    want = ja4(HELLO)
    found = verdict(replay(img, capture, ZEEK_DIR / "ja4"), want)
    if found:
        for p in found:
            print(f"  FAIL {p}")
        return 1
    print(f"  PASS replay through {img.split('@')[0]}: ssl.log ja4 {want}, conn.log local_orig")

    # The check must be able to fail: the same replay with no JA4 package.
    with tempfile.TemporaryDirectory() as tmp:
        empty = pathlib.Path(tmp)
        (empty / "__load__.zeek").write_text("# no JA4: the fixture that must fail\n")
        empty.chmod(0o755)
        blind = verdict(replay(img, capture, empty), want)
    if not any("ja4" in p for p in blind):
        print("  FAIL without the JA4 package the check still passed, so it cannot see a missing ja4")
        return 1
    print("  PASS without the JA4 package the check fails, as it must")
    return 0


def self_test() -> int:
    plain = {
        "ciphers": [0x1301, 0x1302],
        "extensions": [0x0000, 0x0010, 0x000D, 0x002B],
        "alpn": ["http/1.1"],
        "sigalgs": [0x0403],
        "versions": [0x0304],
        "groups": [],
    }
    greased = {**plain, "ciphers": [0x0A0A, *plain["ciphers"]], "extensions": [0x1A1A, *plain["extensions"]]}
    reordered = {
        **plain,
        "ciphers": list(reversed(plain["ciphers"])),
        "extensions": list(reversed(plain["extensions"])),
    }
    no_alpn = {**plain, "alpn": []}
    sig_order = {**plain, "sigalgs": [0x0403, 0x0804]}
    sig_swapped = {**plain, "sigalgs": [0x0804, 0x0403]}
    capture = pcap(HELLO, SNI)
    hello = client_hello(HELLO, SNI)
    cases = [
        ("a: TLS 1.3, SNI, 2 ciphers, 4 extensions, ALPN h1", ja4(plain).split("_")[0], "t13d0204h1"),
        (
            "b: sha256 of the sorted cipher list",
            ja4(plain).split("_")[1],
            hashlib.sha256(b"1301,1302").hexdigest()[:12],
        ),
        (
            "c: extensions without SNI and ALPN, then the signature algorithms",
            ja4(plain).split("_")[2],
            hashlib.sha256(b"000d,002b_0403").hexdigest()[:12],
        ),
        ("GREASE changes nothing", ja4(greased), ja4(plain)),
        ("cipher and extension order change nothing", ja4(reordered), ja4(plain)),
        ("no ALPN gives 00", ja4(no_alpn).split("_")[0][-2:], "00"),
        ("signature algorithm order does change c", ja4(sig_order) != ja4(sig_swapped), True),
        ("the replay's hello: 11 ciphers and 11 extensions after GREASE", ja4(HELLO).split("_")[0], "t13d1111h2"),
        ("pcap magic and link type", capture[:4] + capture[20:24], bytes.fromhex("d4c3b2a1") + b"\x01\x00\x00\x00"),
        ("pcap carries eight packets", capture.count(bytes.fromhex("020000000002020000000001")), 8),
        ("the hello is a TLS handshake record", hello[:1] + hello[5:6], b"\x16\x01"),
        ("the hello's record length is its own", struct.unpack("!H", hello[3:5])[0], len(hello) - 5),
        ("the SNI is in the hello", SNI.encode() in hello, True),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, want {want!r})")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main(sys.argv[1:]))
