#!/usr/bin/env bash
set -euE -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
SYS_LIB="${ROOT_DIR}/bin/lib/sys.sh"

if [[ -r "$SYS_LIB" ]]; then
    # shellcheck disable=SC1090
    source "$SYS_LIB"
fi

PLUGIN_NAME="Extra Theme Fonts Pack"
PLUGIN_TITLE="Extra Theme Fonts Pack"
PLUGIN_DESC="Curated 60+ theme fonts (mono, typewriter, serif, display, retro, sci-fi, gothic) via prebuilt .tar.zst into ~/.local/share/fonts/hyprvibe-extra (zero pacman/AUR)"
PLUGIN_REQUIRES=""

_log_info()    { printf '[INFO] %s\n' "$1"; }
_log_success() { printf '[OK] %s\n' "$1"; }
_log_warn()    { printf '[WARN] %s\n' "$1"; }
_log_error()   { printf '[ERROR] %s\n' "$1" >&2; }

USER_HOME="${USER_HOME:-${HOME}}"
EXTRA_FONTS_TAG="${HYPRVIBE_EXTRA_FONTS_TAG:-extra-fonts-v1}"
EXTRA_FONTS_URL="${HYPRVIBE_EXTRA_FONTS_URL:-https://github.com/IAmBatMan295/hyprvibe/releases/download/${EXTRA_FONTS_TAG}/hyprvibe-extra-fonts.tar.zst}"
EXTRA_FONTS_SHA256_URL="${HYPRVIBE_EXTRA_FONTS_SHA256_URL:-${EXTRA_FONTS_URL}.sha256}"
EXTRA_FONTS_ARCHIVE="${HYPRVIBE_EXTRA_FONTS_ARCHIVE:-}"
EXTRA_FONTS_SHA256="${HYPRVIBE_EXTRA_FONTS_SHA256:-}"
DEST_DIR="${USER_HOME}/.local/share/fonts/hyprvibe-extra"
UNINSTALL=0

usage() {
    cat <<'EOF'
Usage: install.sh [OPTIONS]
  --archive <path>   Install from a local .tar.zst archive (expects <path>.sha256 or --sha256)
  --url <url>        Override release download URL
  --sha256 <hex>     Expected SHA-256 digest of the archive
  --uninstall        Remove ~/.local/share/fonts/hyprvibe-extra and refresh fontconfig
  -h, --help         Show this help
EOF
}

_require_opt() {
    require_opt_arg "$@" || { usage >&2; exit 2; }
}

while (( $# > 0 )); do
    case "$1" in
        --archive)   _require_opt "$@"; EXTRA_FONTS_ARCHIVE="$2"; shift 2 ;;
        --url)       _require_opt "$@"; EXTRA_FONTS_URL="$2"; EXTRA_FONTS_SHA256_URL="${EXTRA_FONTS_URL}.sha256"; shift 2 ;;
        --sha256)    _require_opt "$@"; EXTRA_FONTS_SHA256="$2"; shift 2 ;;
        --uninstall) UNINSTALL=1; shift ;;
        -h|--help)   usage; exit 0 ;;
        *)           _log_error "Unknown option: $1"; usage >&2; exit 2 ;;
    esac
done

refresh_fontconfig() {
    if command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f >/dev/null 2>&1 || _log_warn "fc-cache reported a warning."
    fi
}

if (( UNINSTALL == 1 )); then
    if [[ -d "$DEST_DIR" ]]; then
        rm -rf "$DEST_DIR"
        refresh_fontconfig
        _log_success "Removed ${DEST_DIR} and refreshed fontconfig cache."
    else
        _log_info "${DEST_DIR} is not installed."
    fi
    exit 0
fi

echo "==> Installing Plugin: ${PLUGIN_NAME}"

for tool in tar zstd sha256sum python3; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        _log_error "Missing required tool: ${tool}"
        exit 1
    fi
done

DEST_PARENT="$(dirname "$DEST_DIR")"
mkdir -p "$DEST_PARENT"
WORK_DIR="$(mktemp -d "${DEST_PARENT}/.hyprvibe-extra-work.XXXXXX")"
STAGE_DIR=""
OLD_DIR=""
cleanup() {
    local rc=$?
    if [[ -n "$OLD_DIR" && -d "${OLD_DIR}/prev" && ! -e "$DEST_DIR" ]]; then
        mv "${OLD_DIR}/prev" "$DEST_DIR" || true
    fi
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then rm -rf "$WORK_DIR"; fi
    if [[ -n "$STAGE_DIR" && -d "$STAGE_DIR" ]]; then rm -rf "$STAGE_DIR"; fi
    if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then rm -rf "$OLD_DIR"; fi
    return "$rc"
}
trap cleanup EXIT

ARCHIVE_FILE=""
EXPECTED_SHA=""

if [[ -n "$EXTRA_FONTS_ARCHIVE" ]]; then
    if [[ ! -f "$EXTRA_FONTS_ARCHIVE" ]]; then
        _log_error "Archive not found: ${EXTRA_FONTS_ARCHIVE}"
        exit 1
    fi
    ARCHIVE_FILE="$EXTRA_FONTS_ARCHIVE"
    if [[ -n "$EXTRA_FONTS_SHA256" ]]; then
        EXPECTED_SHA="$(printf '%s' "$EXTRA_FONTS_SHA256" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    elif [[ -f "${EXTRA_FONTS_ARCHIVE}.sha256" ]]; then
        EXPECTED_SHA="$(awk -v want="$(basename "$EXTRA_FONTS_ARCHIVE")" '
            NF == 1 && first == "" { first = tolower($1) }
            NF >= 2 {
                if (first == "") first = tolower($1)
                f = $2; sub(/^\*/, "", f); sub(/^.*\//, "", f)
                if (f == want) { print tolower($1); matched = 1; exit }
            }
            END { if (!matched && first != "") print first }
        ' "${EXTRA_FONTS_ARCHIVE}.sha256")"
    fi
else
    if ! command -v curl >/dev/null 2>&1; then
        _log_error "Missing required tool: curl"
        exit 1
    fi
    ARCHIVE_FILE="${WORK_DIR}/hyprvibe-extra-fonts.tar.zst"
    _log_info "Downloading ${EXTRA_FONTS_URL}..."
    if ! curl -fsSL --retry 3 --connect-timeout 15 -o "$ARCHIVE_FILE" "$EXTRA_FONTS_URL"; then
        _log_error "Failed to download extra fonts archive from ${EXTRA_FONTS_URL}"
        exit 1
    fi
    if [[ -n "$EXTRA_FONTS_SHA256" ]]; then
        EXPECTED_SHA="$(printf '%s' "$EXTRA_FONTS_SHA256" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    else
        SHA_FILE="${WORK_DIR}/hyprvibe-extra-fonts.tar.zst.sha256"
        if ! curl -fsSL --retry 3 --connect-timeout 15 -o "$SHA_FILE" "$EXTRA_FONTS_SHA256_URL"; then
            _log_error "Failed to download SHA-256 checksum from ${EXTRA_FONTS_SHA256_URL}"
            exit 1
        fi
        EXPECTED_SHA="$(awk '{print tolower($1); exit}' "$SHA_FILE")"
    fi
fi

if ! verify_sha256 "$ARCHIVE_FILE" "$EXPECTED_SHA"; then
    exit 1
fi
_log_success "SHA-256 verified."

# Validate archive entry types & names BEFORE extraction (reject links, specials, traversal, non-font payloads)
ENTRY_CHECK_OUT=""
if ! ENTRY_CHECK_OUT="$(python3 - "$ARCHIVE_FILE" <<'PY'
import os, subprocess, sys, tarfile

archive = sys.argv[1]
zproc = subprocess.Popen(["zstd", "-dc", archive], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
font_count = 0
allowed_docs = {"license", "license.txt", "license.md", "ofl.txt", "readme", "readme.txt", "readme.md"}
try:
    with tarfile.open(fileobj=zproc.stdout, mode="r|") as tf:
        for m in tf:
            name = m.name
            if name in ("", ".", "./"):
                continue
            if name.startswith("/") or ".." in name.replace("\\", "/").split("/"):
                print(f"ERR:Unsafe path in archive: {name}")
                sys.exit(1)
            if m.isdir():
                continue
            if not m.isfile():
                print(f"ERR:Refusing non-regular entry (symlink/hardlink/special): {name}")
                sys.exit(1)
            base_low = os.path.basename(name).lower()
            if base_low.endswith((".ttf", ".otf")):
                font_count += 1
            elif base_low in allowed_docs:
                continue
            else:
                print(f"ERR:Refusing unexpected non-font file in archive: {name}")
                sys.exit(1)
except (tarfile.TarError, OSError) as exc:
    print(f"ERR:Malformed archive: {exc}")
    sys.exit(1)
finally:
    zproc.stdout.close()
    err = zproc.stderr.read().decode("utf-8", errors="replace").strip()
    zproc.stderr.close()
    rc = zproc.wait()
    if rc != 0:
        print(f"ERR:zstd decompression failed: {err}")
        sys.exit(1)

if font_count == 0:
    print("ERR:Archive contains no .ttf or .otf font files.")
    sys.exit(1)
print(font_count)
PY
)"; then
    _log_error "${ENTRY_CHECK_OUT#ERR:}"
    exit 1
fi
FONT_COUNT="$ENTRY_CHECK_OUT"

STAGE_DIR="$(mktemp -d "${DEST_PARENT}/.hyprvibe-extra-stage.XXXXXX")"
tar --zstd --no-same-owner --no-same-permissions -xf "$ARCHIVE_FILE" -C "$STAGE_DIR"
find "$STAGE_DIR" -type d -exec chmod 755 {} +
find "$STAGE_DIR" -type f -exec chmod 644 {} +

# Atomic swap with safe rollback on same filesystem
if [[ -d "$DEST_DIR" ]]; then
    OLD_DIR="$(mktemp -d "${DEST_PARENT}/.hyprvibe-extra-old.XXXXXX")"
    mv "$DEST_DIR" "${OLD_DIR}/prev"
fi
mv "$STAGE_DIR" "$DEST_DIR"
STAGE_DIR=""
if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
    rm -rf "$OLD_DIR"
    OLD_DIR=""
fi

refresh_fontconfig
_log_success "Installed ${FONT_COUNT} font file(s) to ${DEST_DIR}."
if [[ "${HYPRVIBE_LOGGING_ACTIVE:-0}" != "1" ]] \
    && [[ -f "${DEST_DIR}/DepartureMono-Regular.otf" ]] \
    && { [[ ! -f "/usr/local/share/fonts/hyprvibe-sddm/DepartureMono-Regular.otf" ]] \
        || ! cmp -s "${DEST_DIR}/DepartureMono-Regular.otf" "/usr/local/share/fonts/hyprvibe-sddm/DepartureMono-Regular.otf"; }; then
    _log_info "Run ./bin/theme-assets-installer.sh --sync to update the SDDM clock font (Departure Mono)."
fi
