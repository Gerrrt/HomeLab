# ADR-0242: Keep one issue for every pinned image's CVEs

**Status:** Accepted · 2027-01 · changes where
[ADR-0186](0186-answer-cve-findings-that-do-not-apply-with-vex.md) shows what
a VEX statement covers

## Context

The weekly CVE scan (#852) kept one issue open per image repository with a
fixable HIGH or CRITICAL finding. On 2027-01-01 that was 50 of the 85 open
issues. Dependabot had no image bump open, so nearly all of them were waiting
on a rebuild only upstream can make. Many were waiting on the same one: a
single BusyBox CVE was in 22 of the issues, and a single Go CVE in 21.

An issue that asks for nothing hides the ones that ask for something. The
end-of-life watch already keeps one issue for all its lines
([ADR-0158](0158-read-every-documented-release-line-against-its-end-of-life.md)),
because a dozen issues would be a dozen notifications for one finding.

## Decision

**The scan keeps one issue, labelled `security`, with a row for every image
repository that has a fixable finding. Garrett chose this on 2027-01-01 over
grouping only the images that share a cause.**

- **The body is this week's picture.** It has a row per image, the findings
  that several images share, and each image's findings in a folded table. The
  tables are cut to fit GitHub's limit; the job summary has more rows.
- **A comment is the notification.** The scan comments only when an image gains
  a finding, comes clean or stops being pinned.
- **Unknown is not clean.** An image that could not be scanned keeps what the
  last scan recorded. The issue names those findings, and its title says the
  count is short.
- **The body is kept under GitHub's limit.** When the tables are not enough to cut, the longest
  lists in the hidden record become fingerprints. The next scan can then say
  that an image's findings changed, but not which are new.
- **The reasons behind a VEX statement move to the job summary.** The issue
  still names each covered finding and its image. Every other rule of ADR-0186
  stands.
- **The first run does the move.** It opens the one issue, then closes each old
  one with a pointer to it. It reads what the old issues recorded, so it
  announces nothing twice.

## Consequences

- The open issue count falls by about 50, and the Glance card that counts
  `security` issues counts findings filed by hand plus one.
- The stack labels are gone from CVE findings. A row names its stacks instead.
- There is no longer an issue per image to discuss. What is worth keeping about
  one image goes in a VEX statement or the changelog. The closed issues keep
  their comments.
- GitHub shows one date for the whole list, so how long an image has been
  waiting is read from the comments.

## Alternatives considered

- **Group only the shared causes.** The images held up only by the Go fix, or
  only by the Alpine one, would share an issue. Most images carry something
  else too, so about 36 issues would be left, and images would move between
  groups as their findings changed.
- **One issue per stack.** Many images run in several stacks, so the same
  finding would be in several issues.
- **Report only what has a bump available.** That is what Dependabot's pull
  requests already say, and it would hide a CRITICAL upstream is slow to fix.
