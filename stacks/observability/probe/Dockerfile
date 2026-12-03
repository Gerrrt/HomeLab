# The login-journey probe (ADR-0163). Built, not pulled, for the reason the
# CD ripper is (ADR-0147): the published Playwright image carries the browsers
# but neither the `playwright` library nor certutil, and the runner needs both.
# The library is the image's own version, from package-lock.json, so the
# browsers it drives are the ones it was built for.
FROM mcr.microsoft.com/playwright:v1.65.2-noble@sha256:d25b33f3d4d72b7cdc149823ebe8ced8df5d9cd2ceb543cfc92e1bfac071d2e5
RUN apt-get update \
 && apt-get install -y --no-install-recommends libnss3-tools \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/probe
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY runner.mjs ./
ENTRYPOINT ["node", "/opt/probe/runner.mjs"]
