#!/usr/bin/env bash
set -euo pipefail

# Build C++ HyprVibeLauncher QML plugin and hyprvibe-dmenu client in Release mode.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
USER_HOME="${USER_HOME:-${HOME}}"
SRC_DIR="${ROOT_DIR}/dotfiles/quickshell/.config/quickshell/Launcher/engine"
PLUGIN_OUT="${ROOT_DIR}/dotfiles/quickshell/.config/quickshell/Launcher/HyprVibeLauncher/libhyprvibelauncher.so"
QMLTYPES_OUT="${ROOT_DIR}/dotfiles/quickshell/.config/quickshell/Launcher/HyprVibeLauncher/hyprvibelauncher.qmltypes"
BIN_OUT="${USER_HOME}/.local/bin/hyprvibe-dmenu"
BUILD_DIR="${XDG_CACHE_HOME:-${USER_HOME}/.cache}/hyprvibe/launcher-build"

if [[ ! -d "$SRC_DIR" ]]; then
    echo "Error: Missing launcher engine source directory: $SRC_DIR" >&2
    exit 1
fi

for tool in cmake g++; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Error: Missing required build tool: $tool" >&2
        exit 1
    fi
done

GENERATOR_ARGS=()
EXPECTED_GENERATOR="Unix Makefiles"
if command -v ninja >/dev/null 2>&1; then
    GENERATOR_ARGS=(-G Ninja)
    EXPECTED_GENERATOR="Ninja"
fi

mkdir -p "$BUILD_DIR" "$(dirname "$BIN_OUT")" "$(dirname "$PLUGIN_OUT")"
if [[ -f "${BUILD_DIR}/CMakeCache.txt" ]]; then
    cached_src="$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "${BUILD_DIR}/CMakeCache.txt" | head -n 1 || true)"
    cached_gen="$(sed -n 's/^CMAKE_GENERATOR:INTERNAL=//p' "${BUILD_DIR}/CMakeCache.txt" | head -n 1 || true)"
    if [[ ( -n "$cached_src" && "$cached_src" != "$SRC_DIR" ) || ( -n "$cached_gen" && "$cached_gen" != "$EXPECTED_GENERATOR" ) ]]; then
        rm -rf "$BUILD_DIR"
        mkdir -p "$BUILD_DIR"
    fi
fi
cmake -S "$SRC_DIR" -B "$BUILD_DIR" "${GENERATOR_ARGS[@]}" -DCMAKE_BUILD_TYPE=Release -DHYPRVIBE_SANITIZERS=OFF
cmake --build "$BUILD_DIR" --target hyprvibelauncher hyprvibe-dmenu --parallel

install -Dm755 "${BUILD_DIR}/hyprvibe-dmenu" "$BIN_OUT"
if [[ ! -f "$PLUGIN_OUT" ]]; then
    echo "Error: Failed to produce QML plugin: $PLUGIN_OUT" >&2
    exit 1
fi
if [[ ! -f "$QMLTYPES_OUT" ]]; then
    echo "Error: Failed to generate QML metadata: $QMLTYPES_OUT" >&2
    exit 1
fi

echo "Built HyprVibe launcher plugin -> $PLUGIN_OUT"
echo "Installed hyprvibe-dmenu -> $BIN_OUT"
