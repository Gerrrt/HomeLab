# HomeLab

**A segmented home network and its observability stack, managed as code.**

HomeLab is the repository that configures one house's network, the services
the household relies on, and a security lab beside them. Every configuration
in it is the configuration that runs, and every push is validated before it
can reach a machine.

This site is the user guide: how the estate is put together, how to read and
check the repository, how a change gets made, and how it stays honest about
what it publishes. The full record, every decision, runbook and changelog
entry, lives in the [repository](https://github.com/Gerrrt/HomeLab) itself.

## Start here

- **[A tour of the estate](guide/tour.md)** explains the design: segments by
  trust, the observability pipeline, the household tier and the lab.
- **[Getting started](guide/getting-started.md)** clones the repository and
  runs the checks CI runs, on your own machine.
- **[Operating it](guide/operating.md)** covers how a merge reaches a host,
  what the timers do, and where an alert sends you.
- **[Making a change](guide/making-a-change.md)** is the path from an idea to
  a merged pull request, and the gates on the way.
- **[Security and privacy](guide/security-and-privacy.md)** says how secrets
  are kept and what is deliberately never published.

## What this site leaves out

This site names no host, no internal address and no credential. The
repository documents its network precisely, for a reader who came looking for
the source; a public site is read by whoever a search engine sends. So the
pages here are written separately, and the build refuses to publish any page
that contains an IP address, a MAC address, a host or segment name from the
inventory, or anything shaped like a secret.
[About this site](reference/about-this-site.md) has the details.

## Write-ups

Exercise write-ups, lab stories and longer pieces on the work behind this
repository are on the portfolio at [g3rt.com](https://g3rt.com).
