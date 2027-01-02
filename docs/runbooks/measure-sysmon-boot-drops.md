# Runbook: Measure what Sysmon drops at boot

**Target:** the lab domain's six guests for §1, `carbuncle` and `siren` for the
rest, driven from `phoenix`
**Time:** about 10 minutes for §1 and §2, about 30 for §3, about 15 for §4
**You will need:** a shell on `phoenix` with `phoenix.env` exported, as for
any lab-domain playbook ([`build-the-lab-domain.md`](build-the-lab-domain.md)),
and the Wazuh dashboard for §4

On `carbuncle` and `siren` Sysmon's driver queue fills at every boot and events
are lost ([#2426](https://github.com/Gerrrt/HomeLab/issues/2426)).
[ADR-0247](../adr/0247-audit-process-creation-where-sysmon-drops-it-at-boot.md)
adds Security event 4688 as a second record of the process creations. This
counts the drops, tests whether the Sysmon config can prevent them, and checks
that 4688 catches what Sysmon misses.

> [!NOTE]
> The scripts were tested only against made-up events, not on a guest. If one
> prints something unexpected on its first run, suspect the script first.

§1 and §2 only read, so run them at any time. §3 and §4 restart guests: do not
start them while an exercise is running on the domain.

Every command runs from `ansible/`. Make the folder for the scripts once:

```bash
mkdir -p ~/sysmon-drops
```

## 1. Count the drops

```bash
cat > ~/sysmon-drops/count.ps1 <<'EOF'
$log = 'Microsoft-Windows-Sysmon/Operational'
$atBoot = [timespan]'00:10:00'
$oldest = (Get-WinEvent -LogName $log -MaxEvents 1 -Oldest).TimeCreated
$boots = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12; StartTime = $oldest - $atBoot } -ErrorAction SilentlyContinue | Sort-Object TimeCreated | ForEach-Object TimeCreated)
$drops = @(Get-WinEvent -FilterHashtable @{ LogName = $log; Id = 255 } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'dropped from driver queue' })

function Add-Drops($events) {
  $sum = @{}
  foreach ($e in $events) {
    foreach ($m in [regex]::Matches($e.Message, '\b([A-Z][A-Za-z]+):(\d+)(?= |\.|$)')) {
      $sum[$m.Groups[1].Value] += [int]$m.Groups[2].Value
    }
  }
  if ($sum.Count) { ($sum.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' ' } else { 'none' }
}

"$env:COMPUTERNAME, Sysmon log since $($oldest.ToUniversalTime().ToString('u'))"
for ($i = 0; $i -lt $boots.Count; $i++) {
  $b = $boots[$i]
  $end = $b + $atBoot
  if ($i + 1 -lt $boots.Count -and $boots[$i + 1] -lt $end) { $end = $boots[$i + 1] }
  if ($end -le $oldest) { continue }
  $note = if ($b -lt $oldest) { '  (partial: the log starts after this boot)' }
  $near = @($drops | Where-Object { $_.TimeCreated -ge $b -and $_.TimeCreated -lt $end })
  "boot $($b.ToUniversalTime().ToString('u'))  dropped: $(Add-Drops $near)$note"
}
$away = @($drops | Where-Object { $t = $_.TimeCreated; -not ($boots | Where-Object { $t -ge $_ -and $t -lt $_ + $atBoot }) })
"away from a boot: $(Add-Drops $away)"
$away | ForEach-Object { "  at $($_.TimeCreated.ToUniversalTime().ToString('u'))" }
EOF
```

```bash
ansible lab_domain -m ansible.builtin.script -a ~/sysmon-drops/count.ps1
```

Each guest prints one line per boot in its Sysmon log, with what was dropped in
the 10 minutes after it, and then any drop away from a boot. On 2026-12-23
`carbuncle` and `siren` had drops at every boot and the servers had none. A
typical boot reads about `ProcessCreate=75` and `RegistryEvent=26500`. Do not
count a boot marked `partial`: the log no longer holds all of it.

Run it again after the servers have had a few more restarts. A server with no
drops over five boots or so can be called unaffected.

**A drop away from a boot** is expected in the minutes before a Windows Update
restart. One with no restart after it is new: put it on the issue.

## 2. Is the queue filled before the filter?

The queue holds 50,000 events and is full when the service starts reading. If
Sysmon filtered first, all 50,000 would then be written to its log. This counts
what was written after the last boot. It can take a few minutes per guest.

```bash
cat > ~/sysmon-drops/written.ps1 <<'EOF'
$log = 'Microsoft-Windows-Sysmon/Operational'
$boot = (Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12 } -MaxEvents 1).TimeCreated
$oldest = (Get-WinEvent -LogName $log -MaxEvents 1 -Oldest).TimeCreated
if ($oldest -gt $boot) { throw 'The Sysmon log no longer reaches back to the last boot: restart and read it sooner' }
$written = @(Get-WinEvent -FilterHashtable @{ LogName = $log; StartTime = $boot; EndTime = $boot.AddMinutes(10) })
"$env:COMPUTERNAME, boot $($boot.ToUniversalTime().ToString('u')): $($written.Count) events written in 10 minutes"
$written | Group-Object Id | Sort-Object Count -Descending | ForEach-Object { "  event $($_.Name): $($_.Count)" }
EOF
```

```bash
ansible endpoints -m ansible.builtin.script -a ~/sysmon-drops/written.ps1
```

- **Far fewer than 50,000:** the queue holds events the config later discards,
  so trimming rules cannot help. §3 is then the only config change worth testing.
- **About 50,000 or more:** filtering may well come first, and a config with
  fewer registry rules could help. Say so on the issue, because ADR-0247 expects
  the opposite.

## 3. Does removing the registry section stop the drops?

On `carbuncle` only. Until the rollback, Sysmon records no registry events
there.

Run §1 first and keep `carbuncle`'s lines as the baseline. Then load a copy of
the config with every `RegistryEvent` block taken out:

```bash
cat > ~/sysmon-drops/no-registry.ps1 <<'EOF'
$dir = 'C:\ProgramData\lab\sysmon'
$xml = New-Object System.Xml.XmlDocument
$xml.Load("$dir\sysmonconfig.xml")
foreach ($rule in @($xml.SelectNodes('//RegistryEvent'))) {
  $group = $rule.ParentNode
  [void]$group.RemoveChild($rule)
  if (-not $group.SelectSingleNode('*')) { [void]$group.ParentNode.RemoveChild($group) }
}
$xml.Save("$dir\no-registry.xml")
& C:\Windows\Sysmon64.exe -c "$dir\no-registry.xml"
if ($LASTEXITCODE -ne 0) { throw "Sysmon -c exited $LASTEXITCODE" }
EOF
```

```bash
ansible carbuncle -m ansible.builtin.script -a ~/sysmon-drops/no-registry.ps1
```

Restart, wait 10 minutes, and count again:

```bash
ansible carbuncle -m ansible.windows.win_reboot
```

```bash
ansible carbuncle -m ansible.builtin.script -a ~/sysmon-drops/count.ps1
```

Read the newest boot's line:

- **No drops:** the driver stops queueing an event type the config leaves out.
  The price is every registry event on the guest, all the time, so adopting it
  is a new ADR, not a follow-up edit.
- **Registry drops gone, others still there:** it helps but does not cure. That
  is a new ADR too.
- **Registry events still dropped:** leaving the section out does not fix this.
  Say so on the issue.

**Roll back, whatever the result.** The role sees that the driver runs another
config and loads the vendored one:

```bash
ansible-playbook lab-domain.yml --tags sysmon --limit carbuncle
```

```bash
ansible carbuncle -m ansible.windows.win_file -a 'path=C:/ProgramData/lab/sysmon/no-registry.xml state=absent'
```

```bash
ansible carbuncle -m ansible.windows.win_reboot
```

```bash
ansible-playbook verify.yml --limit carbuncle
```

*Sysmon runs the vendored config* must pass.

## 4. Does 4688 catch what Sysmon misses?

Apply `Lab - Audit Workstations` first (`lab-domain.yml --tags gpos`), and check
that `verify.yml` passes *Process Creation is audited*. Then restart both guests
and wait 10 minutes:

```bash
ansible endpoints -m ansible.windows.win_reboot
```

```bash
cat > ~/sysmon-drops/cover.ps1 <<'EOF'
$boot = (Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12 } -MaxEvents 1).TimeCreated
$end = $boot.AddMinutes(10)
function Read-Fields($e) {
  $f = @{}
  foreach ($d in ([xml]$e.ToXml()).Event.EventData.Data) { $f[$d.Name] = $d.'#text' }
  $f
}
$audited = @(Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4688; StartTime = $boot; EndTime = $end } -ErrorAction SilentlyContinue | Sort-Object TimeCreated)
$free = @{}
foreach ($e in $audited) {
  $f = Read-Fields $e
  $key = "$([Convert]::ToInt64($f.NewProcessId, 16)) $(Split-Path -Leaf $f.NewProcessName)"
  if (-not $free[$key]) { $free[$key] = New-Object System.Collections.ArrayList }
  [void]$free[$key].Add($e.TimeCreated.ToUniversalTime())
}
$sysmon = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Sysmon/Operational'; Id = 1; StartTime = $boot; EndTime = $end } -ErrorAction SilentlyContinue | ForEach-Object { Read-Fields $_ } | Sort-Object { $_.UtcTime })
# A PID can be reused, so each 4688 answers for one Sysmon event, within 5 seconds.
$missed = @(foreach ($p in $sysmon) {
  $at = [datetime]::ParseExact($p.UtcTime, 'yyyy-MM-dd HH:mm:ss.fff', [cultureinfo]::InvariantCulture)
  $times = $free["$($p.ProcessId) $(Split-Path -Leaf $p.Image)"]
  $hit = $times | Where-Object { [math]::Abs(($_ - $at).TotalSeconds) -le 5 } | Select-Object -First 1
  if ($hit) { $times.Remove($hit) } else { $p }
})

"$env:COMPUTERNAME, boot $($boot.ToUniversalTime().ToString('u')), first 10 minutes"
"4688 events: $($audited.Count)"
if ($audited) { "first 4688: $([int]($audited[0].TimeCreated - $boot).TotalSeconds) s after boot, $((Read-Fields $audited[0]).NewProcessName)" }
"Sysmon event 1: $($sysmon.Count), of which 4688 missed: $($missed.Count)"
$missed | ForEach-Object { "  $($_.UtcTime) $($_.Image)" }
$sec = Get-WinEvent -ListLog Security
"Security log: $($sec.MaximumSizeInBytes / 1MB) MB, oldest event $((Get-WinEvent -LogName Security -MaxEvents 1 -Oldest).TimeCreated.ToUniversalTime().ToString('u'))"
EOF
```

```bash
ansible endpoints -m ansible.builtin.script -a ~/sysmon-drops/cover.ps1
```

- **`4688 missed: 0`** means every process Sysmon did record is in the Security
  log too. That suggests the dropped ones are as well, but does not prove it:
  nothing names those.
- **Missed processes** are listed. If they are all from the first seconds of the
  boot, auditing starts after them and the gap is only partly covered.
- **More 4688s than Sysmon events is normal.** Sysmon's config leaves processes
  out on purpose, so the difference is not the number dropped.
- **The Security log's oldest event** says how far back it reaches. If that is
  less than a day, it needs a larger size.

Then in the Wazuh dashboard's events (`wazuh-events-v5-*`), search for
`event.code: 4688` over the same minutes. Events from both guests should be
there. If not, they exist only on the guest, and that goes on the issue.

## 5. Record it

Add a changelog entry file, `docs/changelog.d/YYYY-MM-DD-sysmon-drops.md`, with
the counts per guest and what §2 to §4 showed, and put the same on the issue.
Then correct the two places that say 4688's coverage is not measured: *Known
exposure* in [`security.md`](../security.md#known-exposure) and the Sysmon
section of [`build-the-lab-domain.md`](build-the-lab-domain.md).

Delete the scripts:

```bash
rm -r ~/sysmon-drops
```
