# The build environment: Ubuntu 26.04 for arm64. On an Apple silicon Mac, Docker runs it natively.
FROM ubuntu:26.04
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    mmdebstrap dosfstools mtools e2fsprogs dpkg-dev apt-utils xz-utils zstd gzip cpio curl ca-certificates \
    python3 git \
  && rm -rf /var/lib/apt/lists/*
