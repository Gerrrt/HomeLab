# Runbook: Build `nidhogg`, the range's web and API target

**Target:** one Linux guest on `gandalf`'s routeless internal bridge `vmbr1`,
running OWASP crAPI with Juice Shop beside it
([#2414](https://github.com/Gerrrt/HomeLab/issues/2414), item 3 of
[ADR-0226](../adr/0226-order-the-red-team-additions-to-the-lab.md)):

| Name | VMID | Template | OS | `vmbr1` address |
| --- | --- | --- | --- | --- |
| `nidhogg` | 105 | 901 | Ubuntu 26.04 LTS | `172.30.30.105` |

It teaches what the range's older targets do not: broken object and function
authorisation, SSRF and token flaws, in an application made of several services.
It is outside code and vulnerable on purpose, so it stays on `gandalf` and never
goes on `Saruman`
([ADR-0224](../adr/0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)).
Nothing watches it, as with every guest on `vmbr1`.

Commands are single lines, written for zsh. Run each where its heading says.

> **Not built yet.** The staging was rehearsed on 2027-01-01 in a cloud VM,
> against two containers standing in for `ragnarok` and `nidhogg` on a network
> with no route out. It found and fixed one fault. The rehearsal had no systemd,
> so `web-target.service` starting at boot is first proven in §5. Nothing here
> has run on `gandalf`.

## 0. What is decided, and why

| What | Value | Why |
| --- | --- | --- |
| Bridge | `vmbr1` only, from the first boot | No way out, and no way in but `ragnarok` and the other targets ([ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)) |
| Address | `172.30.30.105`, static by cloud-init, no gateway | `vmbr1` has no DHCP. An Ubuntu clone honours cloud-init, so there is no in-guest step as the Windows targets have |
| Size | 2 cores, 4 GiB, 40 GiB on `range` | ADR-0226's estimate, to be measured in §5. The rehearsal's containers used about 1.05 GiB together |
| Power | On demand, tagged `target`, `linux`, `on-demand`; not `on_boot`, not backed up | The range's disposable posture ([ADR-0017](../adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)) |
| Images | Pushed from `phoenix` by [`scripts/stage-web-target.sh`](../../scripts/stage-web-target.sh), by the digests in [`range/web-target/compose.yaml`](../../range/web-target/compose.yaml) | `vmbr1` has no route out. The script's header says why not from `ragnarok` |
| Login | `gerrrt`, with `phoenix`'s key, through `ragnarok` | `phoenix` has no address on `vmbr1`. No key is kept on `ragnarok` |

Two limits:

- **The other targets can reach it.** They share the bridge, as all of them do.
  *Reachable from `ragnarok` only* means that nothing off the bridge can reach it.
- **crAPI's chatbot does not work.** It needs an OpenAI key and the internet. Its
  containers still run, so the memory figure is the whole application's.

## 1. The guest, from `phoenix`

1. Add `nidhogg`'s line to `tofu/identities.auto.tfvars`, beside `fafnir`'s,
   with the MAC the example gives it (`BC:24:11:00:00:69`, the VMID in hex). No
   SMBIOS UUID. Then escrow the file again into `TOFU_GUEST_IDENTITIES`
   ([`provision-lab-guests.md`](provision-lab-guests.md)).
2. Load the env, `phoenix.env` first:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && umask 077 && set -a && . ~/.config/proxmox/phoenix.env && . ~/.config/proxmox/gandalf.env && set +a
   ```

3. Plan all four range guests, to read and not to apply. Every one of them now
   states its `bridge`, and a plan aimed at `nidhogg` alone would not show what
   that did to the others:

   ```zsh
   tofu -chdir=tofu plan -target='module.range_guest'
   ```

   It must **add 105 and change nothing else**. The other three keep `vmbr0`, the
   module's default. If 130, 131 or 132 shows as changed, stop.

4. Plan and apply the one guest. The plan must add one VM:

   ```zsh
   tofu -chdir=tofu plan -target='module.range_guest["nidhogg"]' -out=nidhogg.tfplan
   ```

   ```zsh
   tofu -chdir=tofu apply nidhogg.tfplan && rm tofu/nidhogg.tfplan
   ```

   The apply ends when the guest agent reports the address. If it sits at
   *still creating*, read the address as root in `gandalf`'s web UI **Shell**
   with `qm guest exec 105 -- ip -4 addr`.

## 2. Its host key, read through `gandalf`

Other targets on `vmbr1` are made to be rooted and can answer for its address,
so the key is not taken from the network. As root in `gandalf`'s **Shell**:

```zsh
qm guest exec 105 -- cat /etc/ssh/ssh_host_ed25519_key.pub
```

On `phoenix`, put the `ssh-ed25519 AAAA…` part of `out-data` in place of
`PASTE`:

```zsh
ssh-keygen -R 172.30.30.105; echo '172.30.30.105 PASTE' >> ~/.ssh/known_hosts
```

## 3. Docker and the images, from `phoenix`

1. Check the way in. The first command may ask to accept `ragnarok`'s key; check
   it the same way, with `qm guest exec 130`, before saying yes:

   ```zsh
   ssh kali@10.0.30.32 hostname
   ```

   ```zsh
   ssh -J kali@10.0.30.32 gerrrt@172.30.30.105 hostname
   ```

2. Install `skopeo`, which copies images without Docker. Never install Docker
   on `phoenix` or `ragnarok` for this: it turns IP forwarding on
   ([`build-the-playground.md`](build-the-playground.md) §5).

   ```zsh
   sudo apt-get install -y skopeo
   ```

3. Stage it. It needs about 6 GB free in `/var/tmp` while it runs, and removes
   what it wrote:

   ```zsh
   df -h /var/tmp && scripts/stage-web-target.sh
   ```

   It refuses a guest that has a default route. Then it installs Docker, loads
   eleven images, starts everything, and checks from `ragnarok` that each page
   answers. It ends with the memory table §5 asks for. The rehearsal took three
   minutes. It is safe to run again on a guest that has not been attacked.

| From `ragnarok` | What |
| --- | --- |
| `http://172.30.30.105:8888` | crAPI, and `https` on `8443` |
| `http://172.30.30.105:8025` | crAPI's mail. Every message it sends lands here |
| `http://172.30.30.105:3000` | Juice Shop |

## 4. Isolation

1. **Nothing gets out.** As root in `gandalf`'s **Shell**:

   ```zsh
   qm guest exec 105 -- sh -c 'ip -4 route show default; ip -6 route show default; ping -c1 -W2 10.0.30.1; ping -c1 -W2 1.1.1.1'
   ```

   No route is printed, and both pings say `Network is unreachable`.
2. **One NIC, on `vmbr1`.** In the same shell:

   ```zsh
   qm config 105 | grep '^net'
   ```

   One line, with `bridge=vmbr1`.
3. **Nothing off the bridge gets in.** From `phoenix`, without the jump:

   ```zsh
   curl -m 5 http://172.30.30.105:8888/
   ```

   It fails. The same address answers from `ragnarok`, as §3 proved.

## 5. Measure its memory, and take `clean`

1. Restart it, which also proves that the applications start on their own. As
   root in `gandalf`'s **Shell**:

   ```zsh
   qm reboot 105
   ```

2. Use crAPI and Juice Shop for a few minutes from `ragnarok`. Then from
   `phoenix`:

   ```zsh
   ssh -J kali@10.0.30.32 gerrrt@172.30.30.105 'systemctl is-active web-target; sudo docker ps -a --format "{{.Names}} {{.Status}}"; sudo docker stats --no-stream; free -m'
   ```

   `active`, eleven containers up, and the figures. Two of crAPI's containers
   set no limit, `crapi-chatbot` and `chromadb`. The rehearsal, on a cloud VM
   and after light use, read:

   | Container | Used | Limit |
   | --- | --- | --- |
   | `crapi-chatbot` | 321 MiB | None |
   | `crapi-identity` | 301 MiB | 384 MiB |
   | `crapi-workshop` | 116 MiB | 128 MiB |
   | `mongodb` | 106 MiB | 128 MiB |
   | `postgresdb` | 101 MiB | 256 MiB |
   | `juice-shop` | 87 MiB | 512 MiB |
   | `chromadb` | 11 MiB | None |
   | The other four | 27 MiB | 498 MiB |

   `crapi-workshop` runs close to its limit. If it restarts under load, that is
   upstream's limit and not the guest's size.
3. Power it off and take the snapshot every session returns to. As root in
   `gandalf`'s **Shell**:

   ```zsh
   qm shutdown 105 && qm snapshot 105 clean
   ```

## 6. Each session

As root in `gandalf`'s **Shell**, start it with `qm start 105`. Revert it after
every session, because an attacked guest is not trusted again:

```zsh
qm stop 105; qm rollback 105 clean
```

If only an application is broken, `sudo systemctl restart web-target` on the
guest brings back every container. It does not undo changed data.

## 7. Write it down

In one pull request that closes #2414:

- This runbook: the *Not built yet* note becomes *Built*, with the date, what
  differed, and §5's measured memory in place of the rehearsal's.
- `tofu/guests.tf`, if §5 shows the guest needs another size.
- `docs/network.md`, `docs/security.md`, `build-the-playground.md` §6 and the
  diagram lose *not built yet*. `docs/roadmap.md` loses the entry.
- A changelog entry in `docs/changelog.d/`.

## 8. Take it out

Delete the snapshot first, as root in `gandalf`'s **Shell**, with
`qm delsnapshot 105 clean`. Then, from `phoenix`:

```zsh
tofu -chdir=tofu destroy -target='module.range_guest["nidhogg"]'
```

Remove its entry from `tofu/guests.tf` and its identity line, here and in the
escrow, in the same pull request.
