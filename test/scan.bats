#!/usr/bin/env bats
# scan.bats — verify build/scan.sh ignores generated docs/_site output while
# still validating Markdown files under docs/.

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/build" "$WORK/docs/guides" "$WORK/docs/_site"
    cp "$REPO_ROOT/build/scan.sh" "$WORK/build/scan.sh"
    chmod +x "$WORK/build/scan.sh"
    printf '## [Unreleased]\n' > "$WORK/CHANGELOG.md"
    printf '# Guide\n\nSee [index](index.md).\n' > "$WORK/docs/guides/page.md"
    printf '# Index\n' > "$WORK/docs/guides/index.md"
}

teardown() {
    [[ -z "${WORK:-}" ]] || rm -rf -- "$WORK"
}

@test "scan.sh ignores Markdown files under docs/_site" {
    local marker='INTERNAL''-ONLY'
    printf '%s [broken](missing.md)\n' "$marker" > "$WORK/docs/_site/generated.md"
    run "$WORK/build/scan.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"scan: clean"* ]]
}

@test "scan.sh still flags broken local links in docs/" {
    printf '# Broken\n\nSee [missing](does-not-exist.md).\n' > "$WORK/docs/guides/broken.md"
    run "$WORK/build/scan.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"broken local link in docs/guides/broken.md"* ]]
}
