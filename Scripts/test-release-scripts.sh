#!/bin/bash
#
# Tests the scripts that only read and write text: the release scripts release-version.sh,
# changelog-section.sh and update-cask.sh, and emoji-data.swift, which makes the emoji
# picker's data. CI runs it (docs/DESIGN.md §5.4), because the release job that depends on the
# first three runs only when a tag is pushed, and the generator is run only by hand.
#
# It also checks that every shell script in this folder parses. notarize.sh and
# update-emoji-data.sh get no more than that: running the one would send something to Apple,
# and the other downloads.
#
# Everything is written to a temporary directory, which is removed at the end.
#
#   Scripts/test-release-scripts.sh

set -euo pipefail

scripts=$(cd "$(dirname "$0")" && pwd)
repository=$(cd "$scripts/.." && pwd)

work_directory=$(mktemp -d)
trap 'rm -rf "$work_directory"' EXIT

failure_count=0

fail() {
    echo "FAILED: $1" >&2
    failure_count=$((failure_count + 1))
}

# expect_output <what is tested> <expected output> <command...>
# The command must succeed and print exactly the expected text.
expect_output() {
    local description=$1
    local expected=$2
    shift 2

    local actual
    if ! actual=$("$@" 2> "$work_directory/stderr"); then
        fail "$description: the command failed: $(cat "$work_directory/stderr")"
        return
    fi
    if [[ "$actual" != "$expected" ]]; then
        fail "$description: expected '$expected', got '$actual'"
    fi
}

# expect_failure <what is tested> <command...>
# The command must fail and say why on standard error.
expect_failure() {
    local description=$1
    shift

    if "$@" > /dev/null 2> "$work_directory/stderr"; then
        fail "$description: the command succeeded"
        return
    fi
    if [[ ! -s "$work_directory/stderr" ]]; then
        fail "$description: the command failed without a message"
    fi
}


# Every script parses.

for script in "$scripts"/*.sh; do
    if ! bash -n "$script"; then
        fail "$(basename "$script") does not parse"
    fi
done


# release-version.sh

version_of="$scripts/release-version.sh"

expect_output "a first release" "0.1.0" "$version_of" v0.1.0
expect_output "numbers of more than one digit" "12.34.56" "$version_of" v12.34.56
expect_output "a major version" "1.0.0" "$version_of" v1.0.0

expect_failure "a tag without the v" "$version_of" 0.1.0
expect_failure "a tag of two numbers" "$version_of" v0.1
expect_failure "a tag of four numbers" "$version_of" v0.1.0.1
expect_failure "a tag with a suffix" "$version_of" v0.1.0-beta
expect_failure "a tag with a leading zero" "$version_of" v0.01.0
expect_failure "a tag with a capital V" "$version_of" V0.1.0
expect_failure "a tag with text before it" "$version_of" release-v0.1.0
expect_failure "an empty tag" "$version_of" ""
expect_failure "no tag at all" "$version_of"


# changelog-section.sh

section_of="$scripts/changelog-section.sh"
changelog="$work_directory/CHANGELOG.md"

cat > "$changelog" << 'END'
# Changelog

What changed in each release.

## [Unreleased]

## [0.1.10] - 2026-12-24

### Fixed

- The tenth fix.

## [0.1.1]


### Added

- A heading without a date.

### Fixed

- Two blank lines above, one below.

## [0.1.0] - 2026-11-15

- The first release.
- With a [link](https://example.com) and a ## in the middle of a line.

[Unreleased]: https://example.com/compare/v0.1.10...HEAD
[0.1.10]: https://example.com/compare/v0.1.1...v0.1.10
END

expect_output "a section in the middle, heading without a date" \
    "### Added

- A heading without a date.

### Fixed

- Two blank lines above, one below." \
    "$section_of" 0.1.1 "$changelog"

expect_output "the first section with text, heading with a date" \
    "### Fixed

- The tenth fix." \
    "$section_of" 0.1.10 "$changelog"

expect_output "the last section, which ends at the link definitions" \
    "- The first release.
- With a [link](https://example.com) and a ## in the middle of a line." \
    "$section_of" 0.1.0 "$changelog"

expect_failure "a version that has no section" "$section_of" 0.2.0 "$changelog"
# This is what the release job prints when the heading was not renamed before the tag.
if ! grep -q "Rename '## \[Unreleased\]'" "$work_directory/stderr"; then
    fail "a version that has no section: the message does not say what to rename"
fi
expect_failure "a version that is the start of another" "$section_of" 0.1 "$changelog"
expect_failure "a version that is the end of another" "$section_of" 1.10 "$changelog"
# As a pattern, 0.1..0 would match the heading of 0.1.10.
expect_failure "a version whose dots would match as a pattern" "$section_of" 0.1..0 "$changelog"
expect_failure "a section without text" "$section_of" Unreleased "$changelog"
expect_failure "a changelog that does not exist" "$section_of" 0.1.0 "$work_directory/missing.md"
expect_failure "no version at all" "$section_of"

# What looks like the end of a section inside a code block is text of the notes, and so is a
# link definition that is not one of the versions.
fenced_changelog="$work_directory/fenced.md"

cat > "$fenced_changelog" << 'END'
## [0.2.0] - 2026-12-31

- Scripts can print Markdown:

```
## not a heading
[0.1.0]: not a link definition
```

- See [the guide] for more.

[the guide]: https://example.com/guide

- A line after the link definition.

## [0.1.0]

- The first release.
END

expect_output "a section with a code block and a link definition of its own" \
    '- Scripts can print Markdown:

```
## not a heading
[0.1.0]: not a link definition
```

- See [the guide] for more.

[the guide]: https://example.com/guide

- A line after the link definition.' \
    "$section_of" 0.2.0 "$fenced_changelog"

expect_output "the section after one with a code block" \
    "- The first release." \
    "$section_of" 0.1.0 "$fenced_changelog"

# Without its end, a code block would take every later section into the notes.
cat > "$work_directory/unclosed.md" << 'END'
## [0.2.1]

- A code block that is never closed:

```
swift test

## [0.2.0]

- The release before.
END

expect_failure "a section whose code block is never closed" \
    "$section_of" 0.2.1 "$work_directory/unclosed.md"
if ! grep -q "never closed" "$work_directory/stderr"; then
    fail "a section whose code block is never closed: the message does not say so"
fi

# The repository's own changelog: every released version has notes that the release job could
# extract. "Unreleased" is left out, because right after a release it is empty.
if [[ ! -f "$repository/CHANGELOG.md" ]]; then
    fail "the repository has no CHANGELOG.md"
else
    # grep leaves with an error when every heading is "Unreleased", which is no failure.
    released_versions=$(
        sed -n -E 's/^## \[([^]]+)\].*$/\1/p' "$repository/CHANGELOG.md" \
            | grep -v -x Unreleased || true
    )
    for version in $released_versions; do
        if ! "$section_of" "$version" > /dev/null 2> "$work_directory/stderr"; then
            fail "CHANGELOG.md, version $version: $(cat "$work_directory/stderr")"
        fi
    done
fi


# update-cask.sh, on a copy of the cask that the release job copies to the tap.

update_cask="$scripts/update-cask.sh"
cask="$work_directory/openray.rb"
sha256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
other_sha256=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210

cp "$repository/Casks/openray.rb" "$cask"
expect_output "the repository's cask" "" "$update_cask" 1.2.3 "$sha256" "$cask"
expect_output "the version line" '  version "1.2.3"' grep -E '^ *version ' "$cask"
expect_output "the sha256 line" "  sha256 \"$sha256\"" grep -E '^ *sha256 ' "$cask"

# Apart from those two lines the cask is as it was.
changed_line_count=$(diff "$repository/Casks/openray.rb" "$cask" | grep -c '^>' || true)
if [[ "$changed_line_count" -ne 2 ]]; then
    fail "the rewrite changed $changed_line_count lines of the cask, not 2"
fi

# The next release rewrites a cask that already has a hash.
expect_output "a cask that has a hash" "" "$update_cask" 1.2.4 "$other_sha256" "$cask"
expect_output "the version line, rewritten again" '  version "1.2.4"' grep -E '^ *version ' "$cask"
expect_output "the sha256 line, rewritten again" "  sha256 \"$other_sha256\"" \
    grep -E '^ *sha256 ' "$cask"

before_refused_rewrites=$(cat "$cask")
expect_failure "a hash that is too short" "$update_cask" 1.2.5 abc123 "$cask"
expect_failure "a hash in capitals" "$update_cask" 1.2.5 "$(echo "$sha256" | tr a-f A-F)" "$cask"
expect_failure "a hash with another character" "$update_cask" 1.2.5 "${sha256%f}g" "$cask"
expect_failure "a version with a v" "$update_cask" v1.2.5 "$sha256" "$cask"
expect_failure "a cask that does not exist" "$update_cask" 1.2.5 "$sha256" "$work_directory/no.rb"
if [[ "$(cat "$cask")" != "$before_refused_rewrites" ]]; then
    fail "a refused rewrite changed the cask"
fi

grep -v -E '^ *version ' "$cask" > "$work_directory/no-version.rb"
expect_failure "a cask without a version line" \
    "$update_cask" 1.2.5 "$sha256" "$work_directory/no-version.rb"

grep -v -E '^ *sha256 ' "$cask" > "$work_directory/no-sha256.rb"
expect_failure "a cask without a sha256 line" \
    "$update_cask" 1.2.5 "$sha256" "$work_directory/no-sha256.rb"


# emoji-data.swift, on small copies of the three files it reads. They have a toned emoji, a
# hair style with tones, two people of different tones, a keycap, a flag and the lines the
# generator leaves out: an unqualified emoji and the Component group.

emoji_data="$scripts/emoji-data.swift"
emoji_test="$work_directory/emoji-test.txt"
annotations="$work_directory/annotations.json"
derived_annotations="$work_directory/annotationsDerived.json"

cat > "$emoji_test" << 'END'
# emoji-test.txt
# Version: 99.0

# group: Smileys & Emotion

# subgroup: face-smiling
1F600                  ; fully-qualified     # 😀 E1.0 grinning face
263A FE0F              ; fully-qualified     # ☺️ E0.6 smiling face
263A                   ; unqualified         # ☺ E0.6 smiling face
1F929                  ; fully-qualified     # 🤩 E5.0 star-struck
1F519                  ; fully-qualified     # 🔙 E0.6 BACK arrow
1F468 200D 1F469 200D 1F466 ; fully-qualified # 👨‍👩‍👦 E2.0 family: man, woman, boy

# group: People & Body

# subgroup: hand-fingers-closed
1F44D                  ; fully-qualified     # 👍 E0.6 thumbs up
1F44D 1F3FB            ; fully-qualified     # 👍🏻 E1.0 thumbs up: light skin tone
1F44D 1F3FC            ; fully-qualified     # 👍🏼 E1.0 thumbs up: medium-light skin tone
1F44D 1F3FD            ; fully-qualified     # 👍🏽 E1.0 thumbs up: medium skin tone
1F44D 1F3FE            ; fully-qualified     # 👍🏾 E1.0 thumbs up: medium-dark skin tone
1F44D 1F3FF            ; fully-qualified     # 👍🏿 E1.0 thumbs up: dark skin tone

# subgroup: hands
1F91D                  ; fully-qualified     # 🤝 E3.0 handshake
1FAF1 1F3FB 200D 1FAF2 1F3FC ; fully-qualified # 🫱🏻‍🫲🏼 E14.0 handshake: light skin tone, medium-light skin tone

# subgroup: person
1F468 200D 1F9B0       ; fully-qualified     # 👨‍🦰 E11.0 man: red hair
1F468 1F3FB 200D 1F9B0 ; fully-qualified     # 👨🏻‍🦰 E11.0 man: light skin tone, red hair
1F468 1F3FC 200D 1F9B0 ; fully-qualified     # 👨🏼‍🦰 E11.0 man: medium-light skin tone, red hair
1F468 1F3FD 200D 1F9B0 ; fully-qualified     # 👨🏽‍🦰 E11.0 man: medium skin tone, red hair
1F468 1F3FE 200D 1F9B0 ; fully-qualified     # 👨🏾‍🦰 E11.0 man: medium-dark skin tone, red hair
1F468 1F3FF 200D 1F9B0 ; fully-qualified     # 👨🏿‍🦰 E11.0 man: dark skin tone, red hair

# group: Component

# subgroup: skin-tone
1F3FB                  ; component           # 🏻 E1.0 light skin tone

# group: Symbols

# subgroup: keycap
0023 FE0F 20E3         ; fully-qualified     # #️⃣ E0.6 keycap: #

# group: Flags

# subgroup: country-flag
1F1FA 1F1F8            ; fully-qualified     # 🇺🇸 E0.6 flag: United States

#EOF
END

cat > "$annotations" << 'END'
{
  "annotations": {
    "identity": { "language": "en" },
    "annotations": {
      "😀": { "default": ["face", "grin", "grinning", "smile"], "tts": ["grinning face"] },
      "☺": { "default": ["face", "relaxed", "smile"], "tts": ["smiling face"] },
      "🤩": { "default": ["star", "struck"], "tts": ["star-struck"] },
      "🔙": { "default": ["arrow", "back"], "tts": ["BACK arrow"] },
      "👍": { "default": ["+1", "thumb", "up"], "tts": ["thumbs up"] },
      "🤝": { "default": ["agreement", "hand", "handshake"], "tts": ["handshake"] },
      "¤": { "tts": ["currency sign"] }
    }
  }
}
END

cat > "$derived_annotations" << 'END'
{
  "annotationsDerived": {
    "identity": { "language": "en" },
    "annotations": {
      "👨‍🦰": { "default": ["adult", "man", "red hair"], "tts": ["man: red hair"] },
      "👨‍👩‍👦": { "default": ["boy", "family", "man", "woman"], "tts": ["family: man, woman, boy"] },
      "#⃣": { "default": ["keycap"], "tts": ["keycap: #"] },
      "🇺🇸": { "default": ["flag"], "tts": ["flag: United States"] }
    }
  }
}
END

# Keywords that are words of the name are left out, also when the name has them in capitals or
# between hyphens or commas; ☺️ is found in CLDR without its U+FE0F;
# the keycap is left without keywords; the flag gets its country code and the name people use.
tab=$'\t'
expect_output "the emoji data of a small list" \
    "@source${tab}Unicode emoji-test.txt 99.0 and CLDR 1.2.3 annotations. Generated by Scripts/update-emoji-data.sh. Do not edit.
@group${tab}Smileys & Emotion
😀${tab}grinning face${tab}grin|smile
☺️${tab}smiling face${tab}relaxed|smile
🤩${tab}star-struck${tab}
🔙${tab}BACK arrow${tab}
👨‍👩‍👦${tab}family: man, woman, boy${tab}
@group${tab}People & Body
👍${tab}thumbs up${tab}+1|thumb${tab}👍🏻 👍🏼 👍🏽 👍🏾 👍🏿
🤝${tab}handshake${tab}agreement|hand
👨‍🦰${tab}man: red hair${tab}adult${tab}👨🏻‍🦰 👨🏼‍🦰 👨🏽‍🦰 👨🏾‍🦰 👨🏿‍🦰
@group${tab}Symbols
#️⃣${tab}keycap: #${tab}
@group${tab}Flags
🇺🇸${tab}flag: United States${tab}us|usa" \
    swift "$emoji_data" "$emoji_test" "$annotations" "$derived_annotations" 1.2.3

# A toned emoji has all five tones or the data is not made: the picker finds a tone by its
# place in the list.
grep -v "thumbs up: dark skin tone" "$emoji_test" > "$work_directory/four-tones.txt"
expect_failure "an emoji with four of the five tones" \
    swift "$emoji_data" "$work_directory/four-tones.txt" \
    "$annotations" "$derived_annotations" 1.2.3

grep -v '"🤝"' "$annotations" > "$work_directory/no-handshake.json"
expect_failure "an emoji that CLDR has no keywords for" \
    swift "$emoji_data" "$emoji_test" \
    "$work_directory/no-handshake.json" "$derived_annotations" 1.2.3

sed 's/^1F600  *;/1F600 /' "$emoji_test" > "$work_directory/no-semicolon.txt"
expect_failure "a line without its semicolon" \
    swift "$emoji_data" "$work_directory/no-semicolon.txt" \
    "$annotations" "$derived_annotations" 1.2.3
# The line of 😀, which the message has to point at.
if ! grep -q -w "line 7" "$work_directory/stderr"; then
    fail "a line without its semicolon: the message does not name line 7"
fi


if [[ $failure_count -gt 0 ]]; then
    echo "$failure_count checks failed." >&2
    exit 1
fi
echo "The scripts pass their tests."
