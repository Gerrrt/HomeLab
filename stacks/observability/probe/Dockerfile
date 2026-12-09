# The login-journey probe (ADR-0163). Built, not pulled, for the reason the
# CD ripper is (ADR-0147): the published Playwright image carries the browsers
# but neither the `playwright` library nor certutil, and the runner needs both.
# The library is the image's own version, from package-lock.json, so the
# browsers it drives are the ones it was built for.
FROM mcr.microsoft.com/playwright:v1.65.2-noble@sha256:d25b33f3d4d72b7cdc149823ebe8ced8df5d9cd2ceb543cfc92e1bfac071d2e5
# certutil comes from Ubuntu's archive as it stood when this base was built,
# not as it stands on the day of the build (ADR-0184): the snapshot is named
# by the base's own dpkg status time, so one base digest always installs the
# same libnss3-tools, and a Dependabot bump of the base moves both together.
# Only the Ubuntu archive is read; the base's nodesource list is left out.
# libnss3-tools and everything it needs are in main, so only main is fetched,
# and backports not at all. snapshot.ubuntu.com answers 503 often enough that
# it failed CI from 2026-12-09, with only main too, so a failed update or
# install is run again, up to five times, a little longer apart each time:
# apt keeps what it already fetched, and each try fetches only what is missing.
RUN snap="$(date -u -r /var/lib/dpkg/status +%Y%m%dT%H%M%SZ)" \
 && mkdir /tmp/apt-sources \
 && sed -E -e "s#^URIs: .*#URIs: https://snapshot.ubuntu.com/ubuntu/${snap}/#" \
      -e "s#^Components: .*#Components: main#" \
      -e "s#^Suites: noble noble-updates noble-backports\$#Suites: noble noble-updates#" \
      /etc/apt/sources.list.d/ubuntu.sources >/tmp/apt-sources/ubuntu.sources \
 && grep -q "^URIs: https://snapshot.ubuntu.com/ubuntu/${snap}/" /tmp/apt-sources/ubuntu.sources \
 && ! grep -Eq "^Components: .* |^Suites: .*backports" /tmp/apt-sources/ubuntu.sources \
 && apt_snap="-o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts=/tmp/apt-sources -o Acquire::Check-Valid-Until=false -o Acquire::Retries=5" \
 && echo "apt snapshot ${snap}" \
 && try() { n=1; until "$@"; do \
      [ "$n" -ge 5 ] && return 100; \
      echo "apt failed (try $n of 5), again in $((n * 20))s"; \
      sleep $((n * 20)); n=$((n + 1)); done; } \
 && try apt-get ${apt_snap} update --error-on=any \
 && try apt-get ${apt_snap} install -y --no-install-recommends libnss3-tools \
 && rm -rf /var/lib/apt/lists/* /tmp/apt-sources
WORKDIR /opt/probe
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY runner.mjs ./
ENTRYPOINT ["node", "/opt/probe/runner.mjs"]
