# Mirrors the GitHub Actions ubuntu-24.04 runner for local CI and release builds.
# Used by `cargo dev release local`.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    cpio \
    curl \
    e2fsprogs \
    fdisk \
    genisoimage \
    git \
    git-lfs \
    libfontconfig1 \
    libgl1 \
    libssl-dev \
    libx11-6 \
    libxcursor1 \
    libxi6 \
    libxinerama1 \
    libxrandr2 \
    mtools \
    pkg-config \
    qemu-utils \
    unzip \
    zstd \
    && rm -rf /var/lib/apt/lists/*

# Install Rust stable + clippy + rustfmt + cargo-deny
RUN curl -fsSL https://sh.rustup.rs | sh -s -- -y --default-toolchain stable --component clippy,rustfmt \
    && cargo install --locked cargo-deny

# Install Godot 4.8 standard Linux (same version and SHA512 as .github/workflows/ci.yml)
RUN set -eu; \
    file=Godot_v4.8-stable_linux.x86_64; \
    curl -fsSLO --retry 3 "https://github.com/godotengine/godot/releases/download/4.8-stable/$file.zip"; \
    echo "3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b  $file.zip" | sha512sum -c; \
    unzip -q "$file.zip"; \
    mv "$file" /usr/local/bin/godot; \
    chmod +x /usr/local/bin/godot; \
    rm -f "$file.zip"

ENV GODOT_PATH=/usr/local/bin/godot
WORKDIR /workspace
