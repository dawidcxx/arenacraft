# syntax=docker/dockerfile:1
# Two stages, both on the same Ubuntu LTS release (same glibc):
#   builder -> compiles the core with zig
#   runtime -> carries only the shared libraries the binary links
#
# Ubuntu (not Debian) is used because Oracle publishes no arm64 packages in its
# MySQL apt repo, while Debian only ships the mariadb connector - which this
# build rejects (it poisons __cpp_nontype_template_args and lacks
# mysql_ssl_mode). Ubuntu's own libmysqlclient-dev is the real MySQL 8.0 client
# and exists for amd64 and arm64 alike, so no third-party repo is needed and
# the image builds on either architecture.
#
# bun is deliberately absent: database updates run natively via `ac db-update`
# and the runtime image only carries data/sql/updates (base seeding is a
# one-time development operation done by scripts/seed_db).

ARG UBUNTU_VERSION=22.04
# keep in sync with flake.nix's zig (host-libc detection is version sensitive)
ARG ZIG_VERSION=0.17.1

# --- builder ---------------------------------------------------------------
FROM docker.io/library/ubuntu:${UBUNTU_VERSION} AS builder
ARG ZIG_VERSION

ENV DEBIAN_FRONTEND=noninteractive

# gcc is only here to discover Ubuntu's libc paths, not to compile anything.
# Third-party headers arrive through CPATH; Ubuntu's libc paths already cover
# /usr/include, so only mysql.h needs the extra /usr/include/mysql. bzip2
# comes from deps/bzip2 (Debian/Ubuntu ship no bzip2.pc).
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl git xz-utils pkg-config gcc \
        libssl-dev libhiredis-dev zlib1g-dev libreadline-dev \
        libjemalloc-dev libmysqlclient-dev \
    && rm -rf /var/lib/apt/lists/*

ENV CPATH=/usr/include/mysql

# zig bundles clang/lld/libc++, so gcc above is only used for libc detection,
# never as the build compiler. The tarball name uses the kernel arch
# (x86_64 / aarch64), same as uname -m.
RUN ZIG_ARCH="$(uname -m)" \
    && curl -fsSL "https://ziglang.org/download/${ZIG_VERSION}/zig-${ZIG_ARCH}-linux-${ZIG_VERSION}.tar.xz" \
        -o /tmp/zig.tar.xz \
    && tar -xf /tmp/zig.tar.xz -C /opt \
    && ln -s "/opt/zig-${ZIG_ARCH}-linux-${ZIG_VERSION}/zig" /usr/local/bin/zig \
    && rm /tmp/zig.tar.xz \
    && zig libc > /opt/ubuntu-libc.txt \
    && mkdir -p /opt/ubuntu-system \
    && ln -s "/usr/lib/$(gcc -print-multiarch)" /opt/ubuntu-system/lib

WORKDIR /app

# build inputs (see .dockerignore); boost is fetched by zig itself, so the
# zig-pkg cache mount below keeps that layer warm across src changes
COPY build.zig build.zig.zon ./
COPY zig-build zig-build
COPY deps deps
# Keep data-only edits out of the core source layer.
COPY --exclude=dbc-overlay/zon src src
COPY src/dbc-overlay/zon src/dbc-overlay/zon

# These arguments only affect the final build command, not the toolchain layers.
# Use -D options so they participate in zig's configure cache key.
ARG GIT_COMMIT=unknown
ARG GIT_BRANCH=unknown
ARG GIT_DATE=unknown

# The three caches are owned by buildah/podman, not by the host checkout: the
# explicit ids give them a stable, project-scoped key so a nix host's
# .zig-cache can never be reused by this ubuntu build (and vice versa). On a
# podman builder they live under $TMPDIR/buildah-cache-$UID, so point TMPDIR at
# a persistent disk when building on an ephemeral/small machine.
# An explicit Linux target keeps Zig's cache keys independent of the builder's
# kernel version. Supply Ubuntu's libc and library paths for this non-native
# target so it still links against the libraries shipped in the runtime image.
# -Dcpu=znver5: deployment CPUs are AMD EPYC 9005 (Zen 5, EPYC 9645); without
# it zig targets the build host and can emit instructions the server lacks.
RUN --mount=type=cache,id=arenacraft-zig-cache,target=/app/.zig-cache \
    --mount=type=cache,id=arenacraft-zig-pkg,target=/app/zig-pkg \
    --mount=type=cache,id=arenacraft-zig-global,target=/root/.cache/zig \
    LIBC_VERSION="$(getconf GNU_LIBC_VERSION)" \
    && zig build -j"$(nproc)" -Doptimize=ReleaseFast -Dcpu=znver5 \
        -Dtarget="$(uname -m)-linux-gnu.${LIBC_VERSION#glibc }" \
        --libc /opt/ubuntu-libc.txt --search-prefix /opt/ubuntu-system \
        -Dgit-commit="${GIT_COMMIT}" -Dgit-branch="${GIT_BRANCH}" -Dgit-date="${GIT_DATE}" \
        ac --summary new

# --- runtime ---------------------------------------------------------------
FROM docker.io/library/ubuntu:${UBUNTU_VERSION} AS runtime

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        libssl3 libhiredis0.14 zlib1g \
        libreadline8 libtinfo6 libjemalloc2 libmysqlclient21 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /app/zig-out/bin/ac /usr/local/bin/ac

# only pending migrations ship with the image; base dumps are seeded once in
# development (scripts/seed_db) and never enter the runtime image
COPY data/sql/updates /app/sql/updates
ENV AC_SQL_DIR=/app/sql

WORKDIR /app
ARG GIT_COMMIT=unknown
ARG GIT_BRANCH=unknown
ARG GIT_DATE=unknown
RUN printf 'commit=%s\nbranch=%s\ndate=%s\n' "${GIT_COMMIT}" "${GIT_BRANCH}" "${GIT_DATE}" > /app/server-info
