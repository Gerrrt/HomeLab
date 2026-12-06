# The OpenCanary decoy (ADR-0187). Built, not pulled, for the reason the CD
# ripper and the login probe are (ADR-0147): the published thinkst/opencanary
# image is python:3.10-bookworm with build-essential, vim and sudo, about a
# gigabyte of packages a decoy never runs and the weekly CVE scan would report
# every week. This is the slim base and the release from PyPI, every package
# pinned by hash in requirements.txt, so a build installs the same bytes.
FROM python:3.15-slim@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --require-hashes -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt
# OpenCanary reads /etc/opencanaryd/opencanary.conf; compose mounts it there.
# twistd directly, not the `opencanaryd` wrapper: the wrapper calls sudo to
# start and to drop privileges, and there is no sudo here and nothing to drop.
# It runs as nobody from the start; compose lets it bind 21, 23 and 80 with a
# namespaced sysctl rather than a capability. An empty --pidfile writes none,
# so the filesystem can stay read-only.
USER 65534:65534
WORKDIR /tmp
ENTRYPOINT ["twistd", "--nodaemon", "--no_save", "--pidfile=", "--python=/usr/local/bin/opencanary.tac"]
