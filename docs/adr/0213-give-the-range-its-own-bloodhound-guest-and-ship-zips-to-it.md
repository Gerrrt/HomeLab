# ADR-0213: Give the range its own BloodHound guest, and have `ragnarok` ship its zips to it

**Status:** Accepted · 2026-12 · acts on a reopening clause of
[ADR-0081](0081-run-bloodhound-ce-on-a-saruman-guest.md), for range work
only

## Context

On 2026-12-13 Garrett asked whether HackTheBox data should go into `eden`, the
BloodHound CE guest on `Saruman`. It should not:

- **`eden`'s graph is the lab domain's baseline.**
  [ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)
  diffs it against the weakness tags. Foreign domains in it would muddy that.
- **`eden` is in the estate, on `Saruman`.** `ragnarok` sits on HackTheBox's
  VPN, and [ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)
  is reopened if it is given a credential for anything in the estate.
  Uploading to `eden` from `ragnarok` would need one.

Running BloodHound on `ragnarok` itself was considered and set aside. It would
take disk and memory on the daily desktop, and it ties the graph to the box
that gets wrecked and rebuilt
([ADR-0212](0212-repair-ragnarok-in-place-and-rebuild-it-only-when-wrecked.md)).

Garrett also asked that a collection run end with the graph already loaded:
`bhce` runs, and by the time the browser is open, the box's domain is there.

[ADR-0081](0081-run-bloodhound-ce-on-a-saruman-guest.md) put BloodHound on
`Saruman` rather than the range. It lists, as a reason to reopen, "`ifrit`
arriving with a reason to analyse from the range". HackTheBox is that reason.
ADR-0081's main argument against the range was that analysis beside the
attacker confounds "did the detection fire?". It does not apply here: nothing
watches HackTheBox's machines for this lab. ADR-0081 stands for the lab
domain.

## Decision

**A second BloodHound CE guest, `fimbulwinter`, on `gandalf`, for HackTheBox and
other range work. A watcher on `ragnarok` uploads every collector zip to it
as soon as the zip is written.**

### The guest

- **`fimbulwinter`, VMID 131, on `gandalf`.** The name is Garrett's: the
  long winter before Ragnarök, beside `ragnarok` (130) in the range's VMID
  range.
- **On VLAN 30 at `10.0.30.31`, static, beside `gandalf`'s `.30`.**
  `ragnarok`'s outbound scope already passes `10.0.30.0/24` (ADR-0014), so
  nothing on `ragnarok` or `morpheus` changes for it. It is not on `vmbr1`,
  where the deliberately vulnerable targets could reach it.
- **From `tpl-ubuntu-2604` (901), built on `gandalf`.** 901 exists only on
  `Saruman` today. It is built on `gandalf` the way 902 is
  (`build-the-lab-templates.md` §5).
- **4 cores and 8 GiB, always on.** Uploads arrive whenever a box is worked,
  so it cannot be off between sessions as `eden` is. `gandalf` has 32 GB.
  `ragnarok` takes 12 and the three targets about 5, which leaves room. Its
  disks go on the `range` pool.
- **The same stack as `eden`.** `stacks/bloodhound`, with Postgres as both
  the application store and the graph (ADR-0081). Its secrets are its own,
  not `eden`'s.
- **Its UI answers `ragnarok` and Hicks only.** The stack's Caddy filter
  admits `10.0.50.0/24` today. On `fimbulwinter` it also admits `ragnarok`. For
  that, `ragnarok` gets a reservation on `morpheus` at `10.0.30.32`. Its MAC
  is already pinned in `tofu/` (ADR-0077), so the reservation survives a
  rebuild.
- **Not backed up.** The graph is derived from the zips, and ADR-0211 backs
  up the zips. A lost graph is reloaded from them.

### The upload

- **`dotfiles-Offense` is not changed.** `bhce` keeps writing its zip into
  the active box's `loot/bloodhound/`.
- **A watcher on `ragnarok`, `bh-autoingest`, owned by this repository.**
  It is a systemd user service for `kali`, installed by
  `finish-attack-vm.sh`. It watches `~/labs` and `~/engagements` with
  `inotifywait`. When a `.zip` finishes writing anywhere under a
  `loot/bloodhound/` directory, it uploads the zip through BloodHound CE's
  file-upload API: start a job, send the zip, end the job. It also catches
  a SharpHound zip dropped there by hand.
- **One box at a time in the graph.** HackTheBox reuses domain names such as
  `htb.local`, so two boxes' objects would merge. When a zip comes from a
  different box directory than the last upload, the watcher clears the
  graph first. A second zip from the same box is added to what is there.
- **Its login is a BloodHound user on `fimbulwinter`, kept like the console
  password.** It lives in a `0600` file under `~kali/.config/`, and in
  Garrett's password manager. It is not in this repository or in SOPS, as
  ADR-0209 decided for `ragnarok`'s password. Clearing the graph needs the
  Administrator role, so this user has it. The only data on `fimbulwinter` is
  range data.
- **It says what it did.** Each upload and clear is logged to the user
  journal, and a desktop notification says when the box's graph is ready.

## Consequences

- **`ragnarok` holds a credential, but for the range and not the estate.**
  `fimbulwinter` is a range guest on `gandalf`, holding only range data, so
  ADR-0209's reopening clause is not met. Someone who took `ragnarok` could
  read or wipe `fimbulwinter`'s graph. That is data they would already have on
  `ragnarok`.
- **HackTheBox's VPN cannot reach `fimbulwinter`.** `ragnarok` forwards nothing
  (ADR-0014), and `fimbulwinter` is not on the VPN.
- **`fimbulwinter` is reachable from VLAN 30 at the IP layer.** Only Caddy's filter
  keeps the UI to `ragnarok` and Hicks, as it does on `eden`. `sshd` is
  key-only, as on every guest built from 901.
- **`gandalf` runs a second always-on guest.** It reports to the lab's
  observability through Alloy as `eden` does, so `GuestStopped` (ADR-0079)
  covers it.
- **Two BloodHound instances to keep current.** Both run the same
  `stacks/bloodhound` pins, so one Dependabot bump updates both, and each is
  deployed on its own host.
- **The upload depends on BloodHound CE's API.** If a release changes the
  file-upload or clear-database endpoints, the watcher fails and says so in
  the journal. The zip is still on disk, so nothing is lost.
- **This is authored ahead of the build**, as ADR-0081 was. The template on
  `gandalf`, the guest in `tofu/`, the per-host secrets, the Caddy change,
  the reservation and the watcher come in the pull requests that build it.
- **This decision is reopened** if `fimbulwinter` ever needs to hold lab-domain or
  client data, or if HackTheBox work moves off `ragnarok`.
