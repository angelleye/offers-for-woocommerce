#!/bin/bash
#
# Builds offers-for-woocommerce-v<version>.zip for sharing.
#
#   ./build.sh            asks for the version
#   ./build.sh 3.1.8      uses the version given
#
# Sets the version in offers-for-woocommerce.php and in the VERSION constant of
# the public class, then zips the plugin in an offers-for-woocommerce folder so
# it installs from Plugins > Add New > Upload. That is the folder existing
# installs use, and the name the Angell EYE activation and updater plugins use,
# so the zip updates an existing install instead of adding a second copy. Files
# are taken from git: tracked files plus new ones that are not ignored, so
# .DS_Store and other local files never reach the zip. Development-only files
# are skipped.
set -e
set -o pipefail

cd "$(dirname "$0")"
REPO_PATH=$PWD
PLUGIN_SLUG='offers-for-woocommerce'
MAIN_FILE="$PLUGIN_SLUG.php"
CORE_CLASS_FILE='public/class-offers-for-woocommerce.php'

current_version=$(sed -nE 's/^[[:space:]]*\*[[:space:]]*Version:[[:space:]]*([^[:space:]]+).*/\1/p' "$MAIN_FILE" | head -n 1)

version=$1
if [ -z "$version" ]; then
    read -r -p "Version to build [$current_version]: " version
    version=${version:-$current_version}
fi
if ! [[ "$version" =~ ^[0-9]+(\.[0-9]+){1,3}([-+][0-9A-Za-z.-]+)?$ ]]; then
    echo "Error: '$version' is not a valid version (e.g. 3.1.8 or 3.1.8-beta1)."
    exit 1
fi

# --- Version in the plugin header and the core class (const VERSION) ---
set_version() { # file, sed expression, grep pattern that must match once afterwards
    local tmp_file
    tmp_file=$(mktemp)
    sed -E -e "$2" "$1" > "$tmp_file"
    cat "$tmp_file" > "$1"
    rm -f "$tmp_file"
    if [ "$(grep -cE "$3" "$1")" -ne 1 ]; then
        echo "Error: could not set version $version in $1."
        exit 1
    fi
}
set_version "$MAIN_FILE" \
    "s/^([[:space:]]*\*[[:space:]]*Version:[[:space:]]*).*/\1$version/" \
    "Version:[[:space:]]*$version\$"
set_version "$CORE_CLASS_FILE" \
    "s/(const VERSION = ')[^']*(')/\1$version\2/" \
    "const VERSION = '$version';"
echo "Version set to $version in $MAIN_FILE and $CORE_CLASS_FILE"

# --- Copy the plugin files into a staging folder ---
stage_dir=$(mktemp -d)
trap 'rm -rf "$stage_dir"' EXIT
plugin_dir="$stage_dir/$PLUGIN_SLUG"
mkdir -p "$plugin_dir"

file_list="$stage_dir/files.txt"
: > "$file_list"
git ls-files -z --cached --others --exclude-standard -- . \
    ':(exclude,glob)**/.*' \
    ':(exclude,glob)**/*.md' \
    ':(exclude,glob)*.zip' \
    ':(exclude,glob)*.sha256' \
    ':(exclude)build.sh' \
    ':(exclude)composer.json' \
    ':(exclude)composer.lock' \
    ':(exclude)phpcs.xml.dist' \
| while IFS= read -r -d '' file; do
    # Tracked files deleted in the working tree are listed too; skip them.
    if [ -f "$file" ]; then
        printf '%s\0' "$file" >> "$file_list"
    fi
done
tar --null -T "$file_list" -cf - | tar -xf - -C "$plugin_dir"

# --- Zip ---
zip_file="$REPO_PATH/$PLUGIN_SLUG-v$version.zip"
rm -f "$zip_file"
(cd "$stage_dir" && zip -rqX "$zip_file" "$PLUGIN_SLUG")

file_count=$(find "$plugin_dir" -type f | wc -l | tr -d ' ')
echo ""
echo "Built: $zip_file"
echo "Files: $file_count, size: $(du -h "$zip_file" | cut -f1)"
echo "SHA-256: $(shasum -a 256 "$zip_file" | cut -d ' ' -f1)"
