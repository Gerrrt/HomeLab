# The login-journey probe (ADR-0163). Built, not pulled, for the reason the
# CD ripper is (ADR-0147): the published Playwright image carries the browsers
# but neither the `playwright` library nor certutil, and the runner needs both.
# The library is the image's own version, from package-lock.json, so the
# browsers it drives are the ones it was built for.
FROM mcr.microsoft.com/playwright:v1.65.1-noble@sha256:1507cbfc550a63a6b7396791ca4f00df17beb56342d2447b3f106c306f525579
RUN apt-get update \
 && apt-get install -y --no-install-recommends libnss3-tools \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/probe
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY runner.mjs ./
ENTRYPOINT ["node", "/opt/probe/runner.mjs"]
