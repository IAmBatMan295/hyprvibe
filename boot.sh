#!/usr/bin/env bash
# HyprVibe Single-Command Bootstrapper (Arch Linux & CachyOS base / no-desktop installs)
# Usage: curl -fsSL https://raw.githubusercontent.com/IAmBatMan295/hyprvibe/main/boot.sh | bash

set -eEuo pipefail

HYPRVIBE_REPO_URL="${HYPRVIBE_REPO_URL:-https://github.com/IAmBatMan295/hyprvibe.git}"
HYPRVIBE_REF="${HYPRVIBE_REF:-}"
if [[ -n "${HYPRVIBE_TARGET_DIR:-}" ]]; then
    TARGET_DIR="$(realpath -m "$HYPRVIBE_TARGET_DIR")"
elif [[ -d "${HOME}/.local/share/hyprvibe/.git" && ! -d "${HOME}/hyprvibe/.git" ]]; then
    TARGET_DIR="${HOME}/.local/share/hyprvibe"
else
    TARGET_DIR="${HOME}/hyprvibe"
fi

if [[ "$TARGET_DIR" != "$(realpath -m "${HOME}/hyprvibe")" && "$TARGET_DIR" != "$(realpath -m "${HOME}/.local/share/hyprvibe")" ]]; then
    printf '\033[0;91m[ERROR]\033[0m HYPRVIBE_TARGET_DIR must be %s/hyprvibe or %s/.local/share/hyprvibe.\n' "$HOME" "$HOME" >&2
    exit 1
fi
mkdir -p "$(dirname -- "$TARGET_DIR")"

if [[ "${EUID}" -eq 0 ]]; then
    printf '\033[0;91m[ERROR]\033[0m Run boot.sh as a regular user with sudo privileges, not root.\n' >&2
    exit 1
fi

if [[ ! -r /etc/os-release ]]; then
    printf '\033[0;91m[ERROR]\033[0m /etc/os-release not found. HyprVibe requires Arch Linux or CachyOS.\n' >&2
    exit 1
fi

os_id="$(grep -E '^ID=' /etc/os-release | cut -d= -f2 | tr -d '"' || true)"
os_like="$(grep -E '^ID_LIKE=' /etc/os-release | cut -d= -f2 | tr -d '"' || true)"
if [[ "$os_id" != "arch" && "$os_id" != "cachyos" && "$os_like" != *"arch"* && "$os_like" != *"cachyos"* ]]; then
    printf '\033[0;91m[ERROR]\033[0m Unsupported OS (%s). HyprVibe requires Arch Linux or CachyOS.\n' "${os_id:-unknown}" >&2
    exit 1
fi

# Bootstrap git (and gum for monochrome TUI prompts) before cloning
missing_boot=()
command -v git >/dev/null 2>&1 || missing_boot+=(git)
command -v gum >/dev/null 2>&1 || missing_boot+=(gum)
if (( ${#missing_boot[@]} > 0 )); then
    printf '\033[0;90m[INFO]\033[0m Bootstrapping %s...\n' "${missing_boot[*]}"
    if [[ -r /dev/tty ]]; then
        sudo pacman -Sy --needed --noconfirm "${missing_boot[@]}" </dev/tty || {
            command -v git >/dev/null 2>&1 || sudo pacman -Sy --needed --noconfirm git </dev/tty
        }
    else
        sudo pacman -Sy --needed --noconfirm "${missing_boot[@]}" || {
            command -v git >/dev/null 2>&1 || sudo pacman -Sy --needed --noconfirm git
        }
    fi
fi

if [[ -d "${TARGET_DIR}/.git" ]]; then
    printf '\033[0;90m[INFO]\033[0m Updating existing repository at %s...\n' "$TARGET_DIR"
    git -C "$TARGET_DIR" pull --rebase || true
else
    if [[ -e "$TARGET_DIR" ]]; then
        mv "$TARGET_DIR" "${TARGET_DIR}.hyprvibe_bak_$(date +%s)"
    fi
    printf '\033[0;90m[INFO]\033[0m Cloning HyprVibe into %s...\n' "$TARGET_DIR"
    if [[ -n "$HYPRVIBE_REF" ]]; then
        git clone --depth 1 --branch "$HYPRVIBE_REF" "$HYPRVIBE_REPO_URL" "$TARGET_DIR"
    else
        git clone --depth 1 "$HYPRVIBE_REPO_URL" "$TARGET_DIR"
    fi
fi

if [[ ! -t 0 && -r /dev/tty ]]; then
    exec bash "${TARGET_DIR}/bin/install.sh" "$@" </dev/tty
fi
exec bash "${TARGET_DIR}/bin/install.sh" "$@"
