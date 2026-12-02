# Runbook: Rip a disc into Jellyfin

Turn a DVD into a film in Jellyfin's *Movies* library, using `smaug`'s DVD-RW
and MakeMKV in a browser
([ADR-0114](../adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)).
An audio CD goes into Navidrome instead, through whipper from the TrueNAS
shell: [*An audio CD*](#an-audio-cd) below
([ADR-0147](../adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).

---

## Before the first session

[`build-the-nas.md`](build-the-nas.md) §6.11 has to have been done once: the
`Allow 5800 to smaug` pass, the `rips/` and `movies/` folders, and the
*Movies* library in Jellyfin. **Until its Done block exists, it has not
been.**

**This drive reads DVDs and CDs, not Blu-ray.** A Blu-ray case is blue and
carries the Blu-ray logo, and a 4K UHD case is black with *4K Ultra HD*
across the top. Neither will open in this drive, and neither will a
soundtrack pressed on Blu-ray: the kernel reports it as a disc of several
gigabytes, and whipper says it cannot analyse the drive. Put them aside: ADR-0114 says what a Blu-ray
drive would take, and one is on the roadmap's
[*Everything still to buy*](../roadmap.md#everything-still-to-buy).

---

## A session

### 1. Start the ripper

In the TrueNAS shell (**System → Shell**):

```bash
cd /mnt/erebor/apps/converge/HomeLab/stacks/media
sg=$(sed -n 's|^MAKEMKV_SG_DEVICE=/dev/||p' .env)
if [ -n "$sg" ] && [ "$(ls "/sys/class/scsi_generic/$sg/device/block" 2>/dev/null)" = sr0 ]; then
  docker compose --profile rip up -d makemkv
else
  echo "REFUSING: ${sg:-no sg device} is not the DVD drive. See build-the-nas.md §6.11 step 2."
fi
```

**The check is the point, so never skip it.** SCSI-generic numbers follow
probe order and can move after a reboot or a change of drives. `.env` names
the node that was the DVD drive when it was last read, and a node that has
since become a pool disk would hand the container raw SCSI access to it. The
start runs only if the node `.env` names still belongs to `sr0`. If it
refuses, re-read the nodes by §6.11 step 2, change `MAKEMKV_SG_DEVICE` in
`.env.example` in a commit, re-fetch, and start again.

Wait for `docker compose ps makemkv` to read `healthy`, about a minute.

**If `smaug` restarts during a session, the ripper stays down.** Its restart
policy is `"no"`, so the GUI never comes back without someone starting it.
Start it again with the block above, which repeats the check.

### 2. Rip each disc

1. Put the disc in `smaug`'s drive, the 5.25" bay on the front.
2. From a Hicks workstation, open `http://10.0.40.30:5800`. MakeMKV's window
   appears in the page.
3. Click the drive's large icon to open the disc. MakeMKV reads it, which
   takes a minute or two for a DVD.
4. **Choose the main feature.** It is usually the longest title, at the
   film's running time. Untick the rest: trailers, extras and menus.
   - **Several titles the same length** means the disc hides the real film
     among decoys. Look up the film's running time on the case, and pick
     the title whose length and chapter count match it. If two still match,
     rip both, and keep the one that plays in order.
5. **Choose its tracks.** Expand the title. Keep the main audio track in the
   original language and the household's, and the subtitles you want.
   MakeMKV keeps the lossless video; nothing is re-encoded.
6. The output folder is `/output`. Leave it. Click **Make MKV**. A DVD takes
   about 15–30 minutes.
7. Eject from MakeMKV's toolbar or the drive's button, and go to the next
   disc.

### 3. File each rip in the library

Over the share `\\10.0.40.30\media`, signed in as `samwise`, move each file
out of `rips\` into its own folder under `movies\`, named the way Jellyfin
expects:

```text
movies\The Film Title (1999)\The Film Title (1999).mkv
```

The year is what tells Jellyfin which film it is when titles collide. It is a
move within one dataset, so it is instant. Jellyfin picks the film up at its
next scan. **Dashboard → Libraries → Scan All Libraries** brings it in now.

### 4. End the session

In the TrueNAS shell:

```bash
cd /mnt/erebor/apps/converge/HomeLab/stacks/media
docker compose rm -sf makemkv
```

**Do not leave it running.** Its page has no login, and while it runs anything
on CasaBonita can reach it, the game consoles included. Removing the
container is the boundary ADR-0114 chose instead of a password.

---

## An audio CD

whipper rips the CD to FLAC, checks every track against AccurateRip, names
and tags it from MusicBrainz, saves the front cover as `cover.jpg`, and
ejects the disc. There is no browser and no
port: it runs in the TrueNAS shell and exits when the disc is done.
[`build-the-nas.md`](build-the-nas.md) §6.14 has to have been done once.

### 1. Rip it

Put the CD in the drive. In the TrueNAS shell (**System → Shell**):

```bash
cd /mnt/erebor/apps/converge/HomeLab/stacks/media
sg=$(sed -n 's|^MAKEMKV_SG_DEVICE=/dev/||p' .env)
if [ -n "$(docker ps -aq -f name=media-makemkv)" ]; then
  echo "REFUSING: MakeMKV holds the drive. End its session first."
elif [ -n "$sg" ] && [ "$(ls "/sys/class/scsi_generic/$sg/device/block" 2>/dev/null)" = sr0 ]; then
  docker compose --profile cd run --rm cdrip
else
  echo "REFUSING: ${sg:-no sg device} is not the DVD drive. See build-the-nas.md §6.11 step 2."
fi
```

The drive check is *Start the ripper*'s, for the same reason. The other
check keeps the two rippers off one drive.

A 50-minute CD takes about half an hour: a pass over the table of contents
first, then each track read until two reads agree.

- **Thousands of `Q sub-channels with CRC errors` per track** are normal on
  this drive. They are the drive's reads of the track markers, not of the
  audio.
- **`eject -t` failed** at the start is the drive refusing to close its tray
  by software. It is harmless.
- **`inserted disc seems to be a CD-R, --cdr not passed`** means the disc
  is a burned copy, and whipper stops before ripping. A first run of this
  block on 2026-12-01 hit it. To rip it anyway, run the same block with the
  `docker compose` line replaced by the default command plus `--cdr`. An
  argument after `cdrip` replaces the whole command, so all of it is
  repeated:

  ```bash
  docker compose --profile cd run --rm cdrip --eject success cd rip --cdr \
    --unknown --cover-art file -O /output/music \
    --disc-template "%A/%d (%y)/%A - %d" --track-template "%A/%d (%y)/%t - %n"
  ```

  A copy whose burn moved the track gaps or the offset can come back
  `not present in AccurateRip database` or `rip NOT accurate` on every
  track. That is the copy, not this drive.
- **`checksums do not match`** on every try, then **`giving up on track N
  after 5 times`**, means the drive cannot read that track the same way
  twice: a scratch, a smudge, or a fading CD-R. The rip stops there, and the
  disc stays in the drive. The tracks before it are in `rips/music/`, but a
  new run does not keep them: whipper checks a file it finds against the
  checksum it saved, the checksum was in the container's cache, which is
  gone, so it deletes the file and rips the track again. So **move the
  album's own folder, `Album (Year)`, out of `rips/music/`** before running
  again, for example to `rips/<Album>.old`. Move only that folder: other
  albums by the same artist may be waiting beside it. Keep the old copy
  until every track in it is in the new rip or not wanted, since
  `--keep-going` can skip a track the old copy has. Left in place, the files are lost if the disc does not read them a second
  time, and on 2026-12-01 checking them filled `cdrip`'s scratch space and
  stopped the rip. Eject the disc, wipe it from the center straight out to the edge, and run
  the block again with its `docker compose` line replaced by this one, with
  `--cdr` after `rip` as well for a burned copy:

  ```bash
  docker compose --profile cd run --rm cdrip --eject success cd rip \
    --max-retries 20 --keep-going --unknown --cover-art file -O /output/music \
    --disc-template "%A/%d (%y)/%A - %d" --track-template "%A/%d (%y)/%t - %n"
  ```

  `--keep-going` skips a track that still fails, and finishes the album
  without it. The rip's `.log` names the skipped tracks. A burned copy of a
  Reel Big Fish compilation finished this way on 2026-12-01, without one or
  two of its 19 tracks.
- **Several *Matching releases*** means MusicBrainz knows more than one
  pressing with this track list. whipper takes the first. The name is what
  tells them apart in Navidrome, so check it in step 2.

It ends with one line per track. **`rip accurate`** means the track matches
other people's rips of the same pressing. **`rip NOT accurate`** or
**`not present in AccurateRip database`** does not by itself mean a bad rip.
Every track was still read until two reads agreed. Clean the disc and rip
again only if a track sounds wrong.

### 2. File it in the library

The album is in `rips\music\Artist\Album (Year)\`, with a `.log` of the
rip, a `.cue`, an `.m3u` and the cover, `cover.jpg`, beside the FLAC files. Over the share
`\\10.0.40.30\media`, signed in as `samwise`, move the **artist folder**
into `music\`. If the artist is already there, move the album folder into
the artist's folder instead. It is a move within one dataset, so it is
instant. Navidrome picks it up at its next scan.

**Drag it within the share's own window**, onto the `music` folder there. A
drop anywhere on the workstation copies the files off the share and then
deletes them from it, and a delete over SMB skips the Recycle Bin. An album
was lost that way on 2026-11-29. If an album goes missing, restore it from
the root shell by [`build-the-nas.md`](build-the-nas.md) §4.2, which has the
command, or rip the CD again.

**A folder Explorer shows as a short name like `VUOTJ5~2`**, and will not
open, has a character in its name that Windows does not allow, most often
the `:` of a subtitle. The share shows Windows a stand-in instead. Navidrome
is not affected: it goes by the tags. Since 2026-12-01, `whipper.conf` sets
`path_filter_vfat` ([`build-the-nas.md`](build-the-nas.md) §6.14 step 4),
which writes `_` for those characters, so only an album ripped before that,
or by a `cdrip` without the setting, has the problem. Rename it from the
root shell, in the artist's folder, with the album's folder name filled in.
This renames the files with `:` in it first, then the folder, turning each
colon into a dash: `Vault: Greatest Hits` becomes `Vault - Greatest Hits`.

```bash
d="<Album: Subtitle (Year)>"
for f in "$d"/*:*; do mv -n "$f" "$(dirname "$f")/$(basename "$f" | sed 's/: / - /g; s/:/-/g')"; done
mv -n "$d" "$(printf '%s' "$d" | sed 's/: / - /g; s/:/-/g')"
```

The `.cue` and `.m3u` files name the tracks, whose names keep no `:`, so
they still work.

**A CD MusicBrainz does not know** is ripped anyway, under placeholder
names. Rename the folders before you move them, and tag the files with a
desktop tagger such as MusicBrainz Picard: Navidrome goes by the tags, not
the folder names.

**An album with no `cover.jpg`** is one whose release has no front cover in
the Cover Art Archive, or one ripped before 2026-11-29, when the cover was
not fetched; the rip's output says *error fetching cover art* in the first
case. Navidrome then shows a placeholder. To add one, read the album's
release ID from a track's tags, then fetch its front cover into the album
folder, as root, with the folder's path filled in:

```bash
cd "/mnt/erebor/media/music/<Artist>/<Album (Year)>"
id=$(python3 -c 'import re,sys; d=open(sys.argv[1],"rb").read(65536); print(re.search(rb"MUSICBRAINZ_ALBUMID=([0-9a-f-]{36})", d, re.I).group(1).decode())' "$(ls *.flac | head -1)")
curl -fsSL -o cover.jpg "https://coverartarchive.org/release/$id/front-500"
```

If `curl` fails with a 404, the archive has no cover for that release. Any
JPEG of the cover saved as `cover.jpg` in the folder does the same job.

**First time with this drive**, or after replacing it, §6.14 step 4
measures it once. Nothing is measured per disc.

---

## When it goes wrong

- **The drive list is empty.** The container cannot see the drive. Read
  §6.11 step 2 again: the sg node may have moved, and `.env.example` must
  name the one whose block device is `sr0`.
- **A read error partway through.** Clean the disc with a soft cloth from the
  centre outward, and retry once. If it fails again, note the title and move
  on. Some scratched discs will not rip in this drive.
- **MakeMKV says the key is out of date.** The image fetches the current beta
  key on start, so end the session and start a new one. DVDs rip without a
  key in any case.
- **Jellyfin shows the wrong film.** The folder name is the fix: correct the
  title or year, and rescan. **Identify** on the film's menu matches it by
  hand.
- **`cannot analyze the drive: is there a CD in it?`** with a disc in the
  drive means it is not an audio CD. A Blu-ray reads as one here, and this
  drive cannot read it. A DVD is MakeMKV's.
- **`REFUSING: MakeMKV holds the drive`** means a MakeMKV session is still
  up. End it with `docker compose rm -sf makemkv`.
- **`rips\` is filling.** Files there are not in any library. Move them or
  delete them. The pool has room for thousands of DVDs, but nothing cleans
  that folder on its own.
