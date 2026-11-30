# syntax=docker/dockerfile:1
#
# WebZFS container image.
#
# The container ships the web application plus every userland tool it
# drives (zfs/zpool/zdb, smartctl, sanoid/syncoid, lsblk/blkid, lsof...).
# The ZFS *kernel module* must still come from the host: run the
# container privileged with /dev mounted (see docker-compose.yml and
# DOCKER.md). Keep the image's OpenZFS userland close to the host
# module version; override BASE_IMAGE if they drift apart.

ARG BASE_IMAGE=debian:trixie-slim
ARG NODE_IMAGE=node:22-trixie-slim
# (PKMR): Optional package mirror (Nexus "repository" base URL, set by CI); empty means the public npm, PyPI and Debian servers.
ARG PACKAGE_MIRROR=

############################
# Stage 1: CSS / JS assets #
############################
FROM ${NODE_IMAGE} AS assets
ARG PACKAGE_MIRROR
WORKDIR /build
COPY package.json package-lock.json postcss.config.js tailwind.config.js ./
# (TNQG): Cache mounts keep npm, pip and apt downloads on the build engine, so a changed dependency list fetches only what is new.
RUN --mount=type=cache,target=/root/.npm npm ci --no-audit --no-fund ${PACKAGE_MIRROR:+--registry=${PACKAGE_MIRROR}/npm-group/}
COPY src ./src
COPY templates ./templates
COPY static ./static
RUN npm run build:css

################################
# Stage 2: Python virtualenv   #
################################
FROM ${BASE_IMAGE} AS python-build
ARG PACKAGE_MIRROR
ENV DEBIAN_FRONTEND=noninteractive \
    PIP_DISABLE_PIP_VERSION_CHECK=1
# (APMR): With a package mirror, apt reads Debian through it for this step only; the original sources are put back.
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && if [ -n "$PACKAGE_MIRROR" ]; then \
      cp /etc/apt/sources.list.d/debian.sources /tmp/debian.sources.orig \
      && sed -i -e "s#^URIs: http://deb.debian.org/debian-security\$#URIs: ${PACKAGE_MIRROR}/debian-trixie-security#" \
                -e "s#^URIs: http://deb.debian.org/debian\$#URIs: ${PACKAGE_MIRROR}/debian-trixie#" \
                /etc/apt/sources.list.d/debian.sources; \
    fi \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 python3-venv python3-dev build-essential pkg-config \
      libsodium-dev libffi-dev libssl-dev libpam0g-dev \
 && if [ -f /tmp/debian.sources.orig ]; then mv /tmp/debian.sources.orig /etc/apt/sources.list.d/debian.sources; fi
COPY requirements.txt /tmp/requirements.txt
# The venv lives at its final path so its shebangs stay valid when copied.
# (PPMR): With a package mirror, pip installs from its PyPI group (plain HTTP, so its host is trusted).
RUN --mount=type=cache,target=/root/.cache/pip \
    if [ -n "$PACKAGE_MIRROR" ]; then \
      export PIP_INDEX_URL="${PACKAGE_MIRROR}/pypi-group/simple" \
             PIP_TRUSTED_HOST="$(echo "$PACKAGE_MIRROR" | sed -E 's#^[a-z]+://([^/:]+).*#\1#')"; \
    fi \
 && python3 -m venv /opt/webzfs/.venv \
 && SODIUM_INSTALL=system /opt/webzfs/.venv/bin/pip install -r /tmp/requirements.txt

################################
# Stage 3: Runtime             #
################################
FROM ${BASE_IMAGE} AS runtime
ARG PACKAGE_MIRROR
ENV DEBIAN_FRONTEND=noninteractive

# zfsutils-linux lives in Debian's "contrib" component.
# (CUGP): cron runs WebZFS scheduled tasks; the packages' own cron jobs are removed so the host's scrub/trim jobs never run twice.
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && if [ -f /etc/apt/sources.list.d/debian.sources ]; then \
      sed -i 's/^Components: main$/Components: main contrib/' /etc/apt/sources.list.d/debian.sources; \
    fi \
 && if [ -n "$PACKAGE_MIRROR" ]; then \
      cp /etc/apt/sources.list.d/debian.sources /tmp/debian.sources.orig \
      && sed -i -e "s#^URIs: http://deb.debian.org/debian-security\$#URIs: ${PACKAGE_MIRROR}/debian-trixie-security#" \
                -e "s#^URIs: http://deb.debian.org/debian\$#URIs: ${PACKAGE_MIRROR}/debian-trixie#" \
                /etc/apt/sources.list.d/debian.sources; \
    fi \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 \
      zfsutils-linux \
      smartmontools \
      sanoid mbuffer pv lzop zstd openssh-client \
      util-linux lsof procps kmod udev \
      libpam-modules libpam-runtime libsodium23 \
      sudo rsync ca-certificates tini bash cron \
 && rm -f /etc/cron.d/* /etc/cron.hourly/* /etc/cron.daily/* /etc/cron.weekly/* /etc/cron.monthly/* /etc/cron.yearly/* \
 && if [ -f /tmp/debian.sources.orig ]; then mv /tmp/debian.sources.orig /etc/apt/sources.list.d/debian.sources; fi

WORKDIR /opt/webzfs

COPY --from=python-build /opt/webzfs/.venv /opt/webzfs/.venv
COPY . /opt/webzfs
COPY --from=assets /build/static/css/styles.css /opt/webzfs/static/css/styles.css
COPY --from=assets /build/static/vendor /opt/webzfs/static/vendor
COPY docker/entrypoint.sh /usr/local/bin/webzfs-entrypoint

RUN chmod 0755 /usr/local/bin/webzfs-entrypoint \
 && rm -f /opt/webzfs/install*.sh /opt/webzfs/update*.sh \
 && mkdir -p /opt/webzfs/.config/webzfs

# The app runs as root inside the container, so it calls zfs/zpool/etc.
# directly instead of through sudo (see services/utils.py).
# Real environment variables override values from .env.
ENV HOME=/opt/webzfs \
    PATH=/opt/webzfs/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PYTHONPATH=/opt/webzfs \
    PYTHONUNBUFFERED=1 \
    BIND_IP=0.0.0.0 \
    PORT=26619 \
    WEBZFS_SCHEDULER=cron

VOLUME ["/opt/webzfs/.config/webzfs"]
EXPOSE 26619

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python3 -c "import os,urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/' % os.environ.get('PORT','26619'), timeout=4)" || exit 1

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/webzfs-entrypoint"]
CMD ["gunicorn", "-c", "config/gunicorn.conf.py"]
