#!/bin/sh
# ABOUTME: Prepares the runtime user and toolchain state inside the container.
# ABOUTME: Dispatches to pi or a shell after initialization.
set -e

# Register the runtime UID in /etc/passwd before starting pi.
# SSH calls getpwuid(3) and hard-fails without an entry; nss_wrapper is
# unavailable in Wolfi so we append directly.
if ! grep -q "^[^:]*:[^:]*:$(id -u):" /etc/passwd; then
    printf 'piuser:x:%d:%d:piuser:%s:/bin/sh\n' \
        "$(id -u)" "$(id -g)" "${HOME}" >> /etc/passwd
fi

# Keep the bundled compiler in the image and let rustup install other toolchains
# and update its settings in the runtime user's writable home.
export RUSTUP_HOME="${RUSTUP_HOME:-${HOME}/.rustup}"
if [ ! -e "${RUSTUP_HOME}/settings.toml" ]; then
    mkdir -p "${RUSTUP_HOME}/toolchains"
    for toolchain in /usr/local/share/rustup/toolchains/*; do
        if [ ! -e "${RUSTUP_HOME}/toolchains/${toolchain##*/}" ]; then
            ln -s "$toolchain" "${RUSTUP_HOME}/toolchains/"
        fi
    done
    cp /usr/local/share/rustup/settings.toml "${RUSTUP_HOME}/settings.toml"
fi

# Pass through to a shell when invoked via `pi:shell`; otherwise run pi.
case "${1:-}" in
    bash|sh) exec "$@" ;;
    *) exec pi "$@" ;;
esac
