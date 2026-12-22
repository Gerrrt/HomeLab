# whipper, the audio-CD ripper, from Debian's own package. Built on smaug by
# `docker compose build cdrip`; ADR-0147 says why it is built and not pulled.
FROM debian:13-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
# The packages come from Debian's archive as it stood when this base was
# built, not as it stands on the day of the build (ADR-0184). The official
# image names that moment itself: debian.sources carries a commented
# snapshot.debian.org URL above each URIs line. Those become the only URIs,
# so one base digest always installs the same whipper, and a Dependabot bump
# of the base moves both together. Plain http is what snapshot.debian.org
# serves to a base with no CA bundle yet; apt still checks every signature.
RUN mkdir /tmp/apt-sources \
 && sed -E -e '/^URIs: /d' \
      -e 's#^\# (http://snapshot\.debian\.org/archive/[a-z-]+/[0-9]{8}T[0-9]{6}Z)$#URIs: \1#' \
      /etc/apt/sources.list.d/debian.sources >/tmp/apt-sources/debian.sources \
 && test "$(grep -c '^URIs: http://snapshot.debian.org/' /tmp/apt-sources/debian.sources)" -ge 2 \
 && apt_snap="-o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts=/tmp/apt-sources -o Acquire::Check-Valid-Until=false" \
 && grep '^URIs: ' /tmp/apt-sources/debian.sources \
 && apt-get ${apt_snap} update --error-on=any \
 && apt-get ${apt_snap} install -y --no-install-recommends whipper flac eject ca-certificates \
 && rm -rf /var/lib/apt/lists/* /tmp/apt-sources
# A .pth line runs at interpreter start-up; cdrip_copymode.py says why.
# --chmod because COPY keeps the file's mode on the host, and a file root
# fetches into erebor/apps is 0770 root:root, which 65534 cannot read.
# Accepted as it is (audit 2026-12-21, F0926): the path names python3.13, and
# no build step asserts the patch loads. A base bump that moves the
# interpreter would still build, unpatched; the only check is the hand-run
# one in docs/runbooks/build-the-nas.md.
COPY --chmod=0644 cdrip_copymode.py /usr/local/lib/python3.13/dist-packages/
RUN echo 'import cdrip_copymode' > /usr/local/lib/python3.13/dist-packages/cdrip_copymode.pth
ENTRYPOINT ["whipper"]
