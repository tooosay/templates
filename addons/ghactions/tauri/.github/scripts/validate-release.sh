#!/usr/bin/env bash
# Checks a release before anything is built.
# Locally, before tagging (after `git fetch`):  bash .github/scripts/validate-release.sh v1.2.3
# In CI the tag is the ref the workflow runs on.
# DEFAULT_BRANCH: branch the tagged commit must be on (default: main).
# TAURI_DIR: folder holding tauri.conf.json (default: src-tauri).
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }

if [[ -n "${GITHUB_ACTIONS:-}" && "${GITHUB_REF_TYPE:-}" != tag ]]; then
  fail "Run this workflow on a tag (pick it under 'Use workflow from'), not '${GITHUB_REF_NAME:-}'"
fi
tag="${1:-${GITHUB_REF_NAME:-}}"
[[ -n "$tag" ]] || fail "Usage: $0 <tag> (e.g. v1.2.3)"

dir="${TAURI_DIR:-src-tauri}"
conf="$dir/tauri.conf.json"
[[ -f "$conf" ]] || fail "$conf not found (set TAURI_DIR)"

# Only reviewed code gets released: the commit must already be on the default branch
branch="${DEFAULT_BRANCH:-main}"
git merge-base --is-ancestor HEAD "origin/$branch" 2>/dev/null ||
  fail "$(git rev-parse --short HEAD) is not on origin/$branch (merge first; locally run git fetch)"

# The app version: tauri.conf.json "version" (a version, or a path to a package.json),
# else the version in the Cargo.toml next to it
version="$(jq -r '.version // empty' "$conf")"
if [[ "$version" == *.json ]]; then
  version="$(jq -r '.version // empty' "$dir/$version")"
fi
if [[ -z "$version" ]]; then
  manifest="$(realpath "$dir/Cargo.toml")"
  version="$(cargo metadata --format-version 1 --no-deps --manifest-path "$manifest" |
    jq -r --arg m "$manifest" '.packages[] | select(.manifest_path == $m) | .version')"
fi
[[ -n "$version" ]] || fail "No version in $conf or $dir/Cargo.toml"
[[ "$tag" == "v$version" ]] || fail "Tag '$tag' does not match the app version (expected 'v$version')"

# Without these the release has no update files, or installed apps cannot verify them
jq -e '.bundle.createUpdaterArtifacts | . == true or . == "v1Compatible"' "$conf" >/dev/null ||
  fail "Set bundle.createUpdaterArtifacts to true in $conf"
jq -e '(.plugins.updater.pubkey // "") != ""' "$conf" >/dev/null ||
  fail "Set plugins.updater.pubkey in $conf (the .pub file from 'pnpm tauri signer generate')"
jq -e '(.plugins.updater.endpoints // []) | length > 0' "$conf" >/dev/null ||
  fail "Set plugins.updater.endpoints in $conf (e.g. https://github.com/<owner>/<repo>/releases/latest/download/latest.json)"

[[ -f pnpm-lock.yaml ]] || fail "pnpm-lock.yaml is missing: run pnpm install and commit it"

# SemVer pre-release = a '-' before any '+build' metadata
prerelease=false
if [[ "${version%%+*}" == *-* ]]; then prerelease=true; fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "tag=$tag"
    echo "prerelease=$prerelease"
  } >> "$GITHUB_OUTPUT"
fi
echo "OK: $tag (prerelease=$prerelease)"
