# Intune App Catalog - the server version: the same app, in a Linux container behind a reverse proxy.
# Build: docker build -t intune-app-catalog .   Run: see docker-compose.yml and docs/docker.md.
# syntax=docker/dockerfile:1
# 2.80.87: PowerShell installed here, not from Microsoft's powershell image - that one still has 7.5.0 of January 2025, without
# any security fix since (Microsoft says itself: build your own for production). 7.6 is the long-term version, supported until
# November 2028. Bumped by hand: the version and its .deb's SHA-256 (hashes.sha256 of the release); the tests warn when a newer 7.6 is out.
FROM ubuntu:26.04

# sqlite3 reads winget's package index (there's no winget on Linux), msitools reads an MSI's product code and
# version, curl is the health check. Security fixes Ubuntu has published since the base image was built.
# A stalled package mirror fails in seconds and is tried again, instead of holding the build for half an hour
# (CI took 29 minutes on this step once). APT_REFRESH: CI's weekly stamp, so a cached layer still gets the
# security fixes at least weekly; a plain docker build (the release) always runs it fresh.
ARG APT_REFRESH=
ARG PWSH_VERSION=7.6.11
ARG PWSH_SHA256=c57a571e6a72883d7cc17e2f9309350a5e93df5237768438b99845bf317039d6
# A build behind a proxy that inspects TLS: its CA as a build secret (docker build --secret id=buildca,src=ca.pem ...).
RUN --mount=type=secret,id=buildca,required=false \
    if [ -f /run/secrets/buildca ]; then export SSL_CERT_FILE=/run/secrets/buildca; fi; \
    printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\nAcquire::https::Timeout "30";\n' > /etc/apt/apt.conf.d/80-retries \
 && apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends sqlite3 msitools curl ca-certificates tzdata locales \
 && curl -fsSL --retry 5 -o /tmp/pwsh.deb "https://github.com/PowerShell/PowerShell/releases/download/v${PWSH_VERSION}/powershell-lts_${PWSH_VERSION}-1.deb_amd64.deb" \
 && echo "$PWSH_SHA256  /tmp/pwsh.deb" | sha256sum -c - \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends /tmp/pwsh.deb libicu74 libssl3 libgssapi-krb5-2 zlib1g \
 && rm /tmp/pwsh.deb \
 && locale-gen en_US.UTF-8 \
 && rm -rf /var/lib/apt/lists/*

# Microsoft Graph (sign-in and requests) for every user of the image - the app runs as a user without a home of its own.
# 2.80.87: tried up to five times - the PowerShell Gallery answers 502 now and then, and the whole build failed on one.
ARG GRAPH_AUTH_VERSION=2.41.2
RUN --mount=type=secret,id=buildca,required=false \
    if [ -f /run/secrets/buildca ]; then export SSL_CERT_FILE=/run/secrets/buildca; fi; \
    pwsh -NoLogo -NoProfile -Command 'for ($i = 1; ; $i++) { try { Install-PSResource Microsoft.Graph.Authentication -Version $env:GRAPH_AUTH_VERSION -Repository PSGallery -Scope AllUsers -TrustRepository -ErrorAction Stop; break } catch { if ($i -ge 5) { throw }; Write-Host "Try $i of 5: $($_.Exception.Message)"; Start-Sleep -Seconds (10 * $i) } }' \
 && rm -rf /root/.local/share/powershell /root/.cache

# ICA_SERVER: server mode (a sign-in, every address, no app window). HOME on the data volume: the .NET certificate
# store (the connection's certificate) lives there. TEMP/TMPDIR: working files (an installer staged and
# packaged) - on the data volume, not the small /tmp in memory, so a large installer fits.
ENV DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=false LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8
ENV ICA_SERVER=1 ICA_PORT=8080 HOME=/app/data/home TEMP=/app/data/tmp TMPDIR=/app/data/tmp TZ=Europe/Zurich POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off

WORKDIR /app
COPY IntuneDeployment.ps1 LICENSE ./
COPY code ./code
RUN rm -rf /app/code/tests \
 && useradd --system --uid 10001 --home-dir /app/data/home --shell /usr/sbin/nologin ica \
 && mkdir -p /app/data/home /app/data/tmp && chown -R ica:ica /app/data

USER ica
VOLUME ["/app/data"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s CMD curl -fsS http://127.0.0.1:8080/api/health > /dev/null || exit 1
CMD ["pwsh", "-NoLogo", "-NoProfile", "-File", "/app/IntuneDeployment.ps1"]
