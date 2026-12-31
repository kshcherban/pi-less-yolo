# syntax=docker/dockerfile:1
# ABOUTME: Builds the sandboxed pi coding environment and its development tools.
# ABOUTME: Installs shared toolchains for containers running as the host UID.

FROM node:24-alpine3.23

# openssh-client: ssh binary for git-over-SSH (PI_SSH_AGENT=1) and ssh-add.
# docker-cli: docker client so pi can drive the host daemon via the mounted
#   runtime socket (see tasks/pi/_docker_flags). Disable with PI_NO_DOCKER=1.
# bash: shell used by pi:shell and the container smoke tests.
# gcc and musl-dev: C toolchain used by Rust to link binaries on Alpine.
USER root
RUN apk add --no-cache \
        bash \
        curl \
        ca-certificates \
        docker-cli \
        gcc \
        git \
        github-cli \
        musl-dev \
        openssh-client \
        ripgrep \
        tmux \
        vim

# Install mise (GPG-verified via mise-release.asc; secret mount avoids a rootless-Podman/SELinux AVC denial, #99).
RUN --mount=type=secret,id=mise_asc,target=/tmp/mise-release.asc,required=true \
set -e \
&& apk add --no-cache gpg gpg-agent \
&& gpg --import /tmp/mise-release.asc \
&& curl -fsSL https://mise.jdx.dev/install.sh.sig -o /tmp/mise-install.sh.sig \
&& gpg --decrypt /tmp/mise-install.sh.sig > /tmp/mise-install.sh \
&& MISE_VERSION=2026.9.5 MISE_INSTALL_PATH=/usr/local/bin/mise sh /tmp/mise-install.sh \
&& rm /tmp/mise-install.sh.sig /tmp/mise-install.sh \
&& apk del gpg gpg-agent

# ARG (not ENV): available during build, not baked in. At runtime mise defaults
# to ~/.local/share/mise, which the container user can write to.
ARG MISE_DATA_DIR=/usr/local/share/mise

# Install uv via mise and expose uv and uvx on PATH.
RUN set -e \
&& mise install uv@0.12.13 \
&& ln -s "$(mise exec uv@0.12.13 -- which uv)" /usr/local/bin/uv \
&& ln -s "$(mise exec uv@0.12.13 -- which uvx)" /usr/local/bin/uvx

ENV UV_PYTHON_INSTALL_DIR=/usr/local/share/uv/python

# Install Python via uv and expose it on PATH
RUN uv python install 3.14.7 \
    && ln -s "$(uv python find 3.14.7)" /usr/local/bin/python3

# Install Rust with shared binaries; Cargo caches default to the runtime user's home.
# The entrypoint seeds the runtime user's rustup home from this installation.
ARG RUSTUP_HOME=/usr/local/share/rustup
ARG CARGO_HOME=/usr/local/share/cargo
RUN curl --proto "=https" --tlsv1.2 -fsSL https://sh.rustup.rs -o /tmp/rustup-init.sh \
    && sh /tmp/rustup-init.sh -y --no-modify-path --profile minimal --default-toolchain 1.98.0 \
    && rm /tmp/rustup-init.sh
ENV PATH="/home/piuser/.cargo/bin:/usr/local/share/cargo/bin:${PATH}"
RUN rustup toolchain install stable --profile minimal

# Install pi globally
RUN npm install -g "@earendil-works/pi-coding-agent@1.12.0"

# Prepend extension binaries (host-mounted via /pi-agent). Security: binaries
# here can shadow any command; no privilege escalation (--cap-drop=ALL,
# --no-new-privileges), but review ~/.pi/agent/npm-global/bin/ after installs.
ENV PATH="/pi-agent/npm-global/bin:${PATH}"

# /home/piuser: world-writable (1777) so any runtime UID can write here.
# /home/piuser/.ssh: root-owned 755; SSH accepts it and the runtime user can
#   read mounts inside it (700 would block a non-matching UID).
# /etc/passwd: world-writable so the entrypoint can add the runtime UID.
#   SSH calls getpwuid(3) and hard-fails without a passwd entry. Safe here
#   because --cap-drop=ALL and --no-new-privileges block privilege escalation.
# .npmrc sets prefix=/pi-agent/npm-global so extensions persist across restarts.
# Written as a literal file because ENV HOME is not yet set to /home/piuser.
RUN mkdir -p /home/piuser /home/piuser/.ssh \
    && chmod 1777 /home/piuser \
    && chmod 755 /home/piuser/.ssh \
    && chmod a+w /etc/passwd \
    && touch /home/piuser/.ssh/known_hosts \
    && chmod 666 /home/piuser/.ssh/known_hosts \
    && echo "prefix=/pi-agent/npm-global" > /home/piuser/.npmrc

ENV HOME=/home/piuser

# Set vim as the default editor for pi and other tools that honour $EDITOR.
ENV EDITOR=vim \
    VISUAL=vim

COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
