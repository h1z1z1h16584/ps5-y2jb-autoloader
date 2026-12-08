#!/usr/bin/env bash
# Script to download dependency binaries from GitHub releases

set -euo pipefail

# Ensure we are in the project root
cd "$(dirname "$0")/.."

DEST_DIR="src"
mkdir -p "$DEST_DIR"

echo "Checking for curl..."
if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required to download dependencies." >&2
    exit 1
fi

CURL_API=(curl -fsSL -H "Accept: application/vnd.github+json")
if [ -n "${GITHUB_TOKEN:-}" ]; then
    CURL_API+=(-H "Authorization: Bearer $GITHUB_TOKEN")
elif [ -n "${GH_TOKEN:-}" ]; then
    CURL_API+=(-H "Authorization: Bearer $GH_TOKEN")
fi

find_submodule_dir() {
    local name="$1"
    if [ -e "third_party/$name/.git" ] || [ -d "third_party/$name" ]; then
        printf '%s\n' "third_party/$name"
    elif [ -e "$name/.git" ] || [ -d "$name" ]; then
        printf '%s\n' "$name"
    else
        printf '%s\n' ""
    fi
}

resolve_dep_release_url() {
    local sub_name="$1"
    local repo="$2"
    local ext_regex="$3"

    local sub_dir
    sub_dir=$(find_submodule_dir "$sub_name")

    local tag=""
    if [ -n "$sub_dir" ] && [ -e "$sub_dir/.git" ]; then
        tag=$(git -C "$sub_dir" tag --points-at HEAD 2>/dev/null | sort -V | tail -n 1 || true)
    fi

    local full_hash=""
    local short_hash=""
    if [ -n "$sub_dir" ]; then
        full_hash=$(git rev-parse ":$sub_dir" 2>/dev/null || git ls-tree HEAD "$sub_dir" 2>/dev/null | awk '{print $3}' || true)
        short_hash="${full_hash:0:7}"
    fi

    local url=""
    if [ -n "$tag" ]; then
        local release_json
        release_json=$("${CURL_API[@]}" "https://api.github.com/repos/$repo/releases/tags/$tag" 2>/dev/null || true)
        url=$(printf '%s' "$release_json" | grep -oE "https://github\.com/$repo/releases/download/[^\"]*$ext_regex" | head -n 1 || true)
    fi

    if [ -z "$url" ] && [ -n "$short_hash" ]; then
        local all_releases
        all_releases=$("${CURL_API[@]}" "https://api.github.com/repos/$repo/releases?per_page=50" 2>/dev/null || true)
        local candidate_tag
        candidate_tag=$(printf '%s' "$all_releases" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | cut -d'"' -f4 | grep -F "$short_hash" | sort -V | tail -n 1 || true)
        if [ -n "$candidate_tag" ]; then
            url=$("${CURL_API[@]}" "https://api.github.com/repos/$repo/releases/tags/$candidate_tag" 2>/dev/null | grep -oE "https://github\.com/$repo/releases/download/[^\"]*$ext_regex" | head -n 1 || true)
        fi
    fi

    if [ -z "$url" ]; then
        echo "Error: Could not retrieve release URL for $repo matching pinned submodule ($tag / $short_hash)." >&2
        exit 1
    fi

    printf '%s\n' "$url"
}

echo "Resolving release URL for pinned ps5-elfldr..."
ELFLDR_URL=$(resolve_dep_release_url "ps5-elfldr" "itsPLK/ps5-elfldr" '\.elf')

echo "Resolving release URL for pinned ps5-kexp..."
KEXP_URL=$(resolve_dep_release_url "ps5-kexp" "itsPLK/ps5-kexp" '\.bin')

echo "Targeting ps5-unified-autoloader release v0.1.5-915a65e..."
AUTOLOADER_TAG="v0.1.5-915a65e"
AUTOLOADER_REPO="itsPLK/ps5-unified-autoloader"

# Fetch release metadata specifically for tag v0.1.5-915a65e
RELEASE_JSON=$("${CURL_API[@]}" "https://api.github.com/repos/$AUTOLOADER_REPO/releases/tags/$AUTOLOADER_TAG")
AUTOLOADER_URL=$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$AUTOLOADER_REPO/releases/download/[^\"]*\.elf" | head -n 1 || true)

if [ -z "$AUTOLOADER_URL" ]; then
    echo "Error: Could not find .elf asset in release $AUTOLOADER_TAG for $AUTOLOADER_REPO" >&2
    exit 1
fi

ELFLDR_VER=$(printf '%s' "$ELFLDR_URL" | grep -oE 'download/[^/]+' | cut -d'/' -f2)
KEXP_VER=$(printf '%s' "$KEXP_URL" | grep -oE 'download/[^/]+' | cut -d'/' -f2)
AUTOLOADER_VER="$AUTOLOADER_TAG"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
        echo "elfldr_ver=${ELFLDR_VER}"
        echo "kexp_ver=${KEXP_VER}"
        echo "unified_autoloader_ver=${AUTOLOADER_VER}"
    } >> "$GITHUB_OUTPUT"
fi

# Clean old dependency files
echo "Cleaning old binaries from $DEST_DIR..."
rm -f \
    "$DEST_DIR"/kexp-*.bin \
    "$DEST_DIR"/elfldr-ps5-*.elf \
    "$DEST_DIR"/kexp_v*.bin \
    "$DEST_DIR"/elfldr*.elf \
    "$DEST_DIR"/ps5-unified-autoloader*.elf

ELFLDR_FILE="elfldr-ps5-${ELFLDR_VER}.elf"
KEXP_FILE="kexp-${KEXP_VER}.bin"
AUTOLOADER_FILE="ps5-unified-autoloader.elf"

# Download assets
echo "Downloading $ELFLDR_URL to $DEST_DIR/$ELFLDR_FILE..."
curl -fsSL -o "$DEST_DIR/$ELFLDR_FILE" "$ELFLDR_URL"

echo "Downloading $KEXP_URL to $DEST_DIR/$KEXP_FILE..."
curl -fsSL -o "$DEST_DIR/$KEXP_FILE" "$KEXP_URL"

echo "Downloading $AUTOLOADER_URL to $DEST_DIR/$AUTOLOADER_FILE..."
curl -fsSL -o "$DEST_DIR/$AUTOLOADER_FILE" "$AUTOLOADER_URL"

echo "Successfully downloaded all dependencies!"
echo "Dependency versions:"
echo "  - elfldr: $ELFLDR_VER"
echo "  - kexp: $KEXP_VER"
echo "  - unified-autoloader: $AUTOLOADER_VER"
ls -la "$DEST_DIR"
