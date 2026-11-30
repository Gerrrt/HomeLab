# whipper, the audio-CD ripper, from Debian's own package. Built on smaug by
# `docker compose build cdrip`; ADR-0147 says why it is built and not pulled.
FROM debian:13-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
RUN apt-get update \
 && apt-get install -y --no-install-recommends whipper flac eject ca-certificates \
 && rm -rf /var/lib/apt/lists/*
# A .pth line runs at interpreter start-up; cdrip_copymode.py says why.
# --chmod because COPY keeps the file's mode on the host, and a file root
# fetches into erebor/apps is 0770 root:root, which 65534 cannot read.
COPY --chmod=0644 cdrip_copymode.py /usr/local/lib/python3.13/dist-packages/
RUN echo 'import cdrip_copymode' > /usr/local/lib/python3.13/dist-packages/cdrip_copymode.pth
ENTRYPOINT ["whipper"]
