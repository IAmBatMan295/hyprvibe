#!/usr/bin/env bash
set -euo pipefail

# Maintainer helper: build a compact prebuilt .tar.zst + .sha256 extra font pack
# from clean Latin .ttf/.otf files for GitHub Release hosting (zero git bloat).

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
SYS_LIB="${ROOT_DIR}/bin/lib/sys.sh"

if [[ -r "$SYS_LIB" ]]; then
    # shellcheck disable=SC1090
    source "$SYS_LIB"
fi

SOURCE_DIR="/usr/share/fonts"
OUT_ARCHIVE="${ROOT_DIR}/dist/hyprvibe-extra-fonts.tar.zst"
MAX_FILE_MB=5
RELEASE_TAG="extra-fonts-v1"

usage() {
    cat <<'EOF'
Usage: build-pack.sh [OPTIONS]
  --source-dir <dir>   Source font directory (default: /usr/share/fonts)
  --out <path>         Output .tar.zst path (default: dist/hyprvibe-extra-fonts.tar.zst)
  --max-file-mb <N>    Skip individual font files larger than N MiB (default: 5)
  --tag <tag>          GitHub release tag shown in upload hint (default: extra-fonts-v1)
  -h, --help           Show this help
EOF
}

_require_opt() {
    require_opt_arg "$@" || { usage >&2; exit 2; }
}

while (( $# > 0 )); do
    case "$1" in
        --source-dir)  _require_opt "$@"; SOURCE_DIR="$2"; shift 2 ;;
        --out)         _require_opt "$@"; OUT_ARCHIVE="$2"; shift 2 ;;
        --max-file-mb) _require_opt "$@"; MAX_FILE_MB="$2"; shift 2 ;;
        --tag)         _require_opt "$@"; RELEASE_TAG="$2"; shift 2 ;;
        -h|--help)     usage; exit 0 ;;
        *)             echo "Error: Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

for tool in tar zstd sha256sum python3; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Error: Missing required tool: ${tool}" >&2
        exit 1
    fi
done

if [[ ! -d "$SOURCE_DIR" ]]; then
    echo "Error: Source directory not found: ${SOURCE_DIR}" >&2
    exit 1
fi

if [[ ! "$MAX_FILE_MB" =~ ^[0-9]+$ || "$MAX_FILE_MB" -lt 1 ]]; then
    echo "Error: --max-file-mb must be a positive integer." >&2
    exit 2
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hyprvibe-fontpack.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
STAGE_DIR="${WORK_DIR}/stage"
mkdir -p "$STAGE_DIR" "$(dirname "$OUT_ARCHIVE")"

STATS="$(python3 - "$SOURCE_DIR" "$STAGE_DIR" "$MAX_FILE_MB" <<'PY'
import os, re, shutil, sys

src_root, stage_dir, max_mb = sys.argv[1], sys.argv[2], int(sys.argv[3])
max_bytes = max_mb * 1024 * 1024

# Exclude core/system/huge/Nerd-patched/duplicate fonts so the pack stays compact & clean
EXCLUDE_RE = re.compile(
    r"(noto|nerdfont|nerd\s*font|monaspace|monaspice|iosevka|shippori|tt2020|"
    r"ac437|px437|mx437|bm437|ibm\s*plex|ibmplex|junicode|dejavu|liberation|"
    r"bitstream|adwaita|cantarell|freesans|freeserif|freemono|awesome|fontawesome|"
    r"icomoon|symbols\s*nerd|orbitron|audiowide|oxanium|0xproto|jetbrains|"
    r"juliamono|firasanscondensed|firasanscompressed)",
    re.IGNORECASE,
)

# Secondary extreme-weight / narrow-width static cuts (skipped only to keep pack fast & lean)
SECONDARY_CUT_RE = re.compile(
    r"[-_](?:Thin|ExtraLight|UltraLight|Hairline|Black|Heavy|Ultra|"
    r"Condensed|Compressed|Expanded|Extended|SemiWide|Wide|Narrow)(?:Italic)?\.(?:ttf|otf)$",
    re.IGNORECASE,
)

copied = 0
total_bytes = 0
seen_names = set()
allowed_docs = {"license", "license.txt", "license.md", "ofl.txt", "readme", "readme.txt", "readme.md"}
for root, dirs, files in os.walk(src_root):
    dirs.sort()
    for fn in sorted(files):
        low = fn.lower()
        is_font = low.endswith((".ttf", ".otf"))
        is_doc = low in allowed_docs
        if not is_font and not is_doc:
            continue
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, src_root)
        if is_font and (EXCLUDE_RE.search(rel) or EXCLUDE_RE.search(fn)):
            continue
        if is_font and SECONDARY_CUT_RE.search(fn):
            continue
        try:
            sz = os.path.getsize(full)
        except OSError:
            continue
        if sz == 0 or (is_font and sz > max_bytes):
            continue
        if fn in seen_names:
            print(f"WARN: duplicate basename skipped: {rel}", file=sys.stderr)
            continue
        seen_names.add(fn)
        shutil.copy2(full, os.path.join(stage_dir, fn))
        if is_font:
            copied += 1
            total_bytes += sz

print(f"{copied} {total_bytes}")
PY
)"

FILE_COUNT="${STATS%% *}"
RAW_BYTES="${STATS##* }"

if (( FILE_COUNT == 0 )); then
    echo "Error: No eligible font files found in ${SOURCE_DIR}." >&2
    exit 1
fi

tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='UTC 2026-01-01' \
    -C "$STAGE_DIR" -cf - . | zstd -q -T0 -12 -f -o "$OUT_ARCHIVE"

DIGEST="$(sha256sum "$OUT_ARCHIVE" | awk '{print $1}')"
printf '%s  %s\n' "$DIGEST" "$(basename "$OUT_ARCHIVE")" > "${OUT_ARCHIVE}.sha256"

COMPRESSED_BYTES="$(wc -c < "$OUT_ARCHIVE")"
RAW_MIB="$(awk -v b="$RAW_BYTES" 'BEGIN{printf "%.2f", b / 1048576}')"
COMP_MIB="$(awk -v b="$COMPRESSED_BYTES" 'BEGIN{printf "%.2f", b / 1048576}')"

echo "Built ${OUT_ARCHIVE}"
echo "  Files        : ${FILE_COUNT}"
echo "  Uncompressed : ${RAW_MIB} MiB"
echo "  Compressed   : ${COMP_MIB} MiB"
echo "  SHA-256      : ${DIGEST}"
echo "  Upload cmd   : gh release upload ${RELEASE_TAG} \"${OUT_ARCHIVE}\" \"${OUT_ARCHIVE}.sha256\" --clobber  (or gh release create if new)"
