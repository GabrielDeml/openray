#!/bin/bash
#
# Downloads Unicode's list of emoji and CLDR's English emoji keywords at the versions pinned
# below, and makes the emoji picker's data from them with emoji-data.swift
# (docs/DESIGN.md §4.12). The result,
# Packages/OpenRayCore/Sources/OpenRayCore/Resources/emoji.tsv, is committed: nothing is
# downloaded when OpenRay is built or run.
#
# To move to a new Unicode or CLDR release, change the pin, run this, look at what changed in
# the file and commit it. Both sources are under the Unicode License V3, whose text is in
# OpenRay/Resources/Licenses/Unicode-LICENSE.txt.
#
#   Scripts/update-emoji-data.sh

set -euo pipefail

unicode_version=18.0.0
cldr_version=49.0.0

emoji_test_url="https://www.unicode.org/Public/$unicode_version/emoji/emoji-test.txt"
cldr_json="https://raw.githubusercontent.com/unicode-org/cldr-json/$cldr_version/cldr-json"
annotations_url="$cldr_json/cldr-annotations-full/annotations/en/annotations.json"
derived_annotations_url="$cldr_json/cldr-annotations-derived-full/annotationsDerived/en/annotations.json"

scripts=$(cd "$(dirname "$0")" && pwd)
repository=$(cd "$scripts/.." && pwd)
output="$repository/Packages/OpenRayCore/Sources/OpenRayCore/Resources/emoji.tsv"

work_directory=$(mktemp -d)
trap 'rm -rf "$work_directory"' EXIT

download() {
    local url=$1
    local file=$2

    echo "Downloading $url"
    curl --fail --silent --show-error --location --output "$file" "$url"
}

download "$emoji_test_url" "$work_directory/emoji-test.txt"
download "$annotations_url" "$work_directory/annotations.json"
download "$derived_annotations_url" "$work_directory/annotationsDerived.json"

# Written next to the downloads first, so that a generator that fails halfway leaves the
# committed file as it was.
swift "$scripts/emoji-data.swift" \
    "$work_directory/emoji-test.txt" \
    "$work_directory/annotations.json" \
    "$work_directory/annotationsDerived.json" \
    "$cldr_version" \
    > "$work_directory/emoji.tsv"
mv "$work_directory/emoji.tsv" "$output"

emoji_count=$(grep -c -v '^@' "$output")
echo "$emoji_count emoji written to $output"
