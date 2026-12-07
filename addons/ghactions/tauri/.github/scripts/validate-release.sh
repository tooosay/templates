#!/usr/bin/env bash
# Checks a release before anything is built.
# Locally, before tagging (after `git fetch`):  bash .github/scripts/validate-release.sh v1.2.3
# In CI the tag is the ref the workflow runs on.
# DEFAULT_BRANCH: branch the tagged commit must be on (default: main).
set -euo pipefail

readonly CONF=src-tauri/tauri.conf.json
TAG=

fail() { echo "::error::$*"; exit 1; }

# Sets TAG. Not called in $(...), so fail's message reaches the log
resolve_tag() {
  if [[ -n "${GITHUB_ACTIONS:-}" && "${GITHUB_REF_TYPE:-}" != tag ]]; then
    fail "Run this workflow on a tag (pick it under 'Use workflow from'), not '${GITHUB_REF_NAME:-}'"
  fi
  TAG="${1:-${GITHUB_REF_NAME:-}}"
  [[ -n "$TAG" ]] || fail "Usage: $0 <tag> (e.g. v1.2.3)"
}

# Only reviewed code gets released: the commit must already be on the default branch
check_on_default_branch() {
  local branch="${DEFAULT_BRANCH:-main}"
  git merge-base --is-ancestor HEAD "origin/$branch" 2>/dev/null ||
    fail "$(git rev-parse --short HEAD) is not on origin/$branch (merge first; locally run git fetch)"
}

# The tag must name the app version, which lives in tauri.conf.json
check_version() {
  local tag="$1" version
  version="$(jq -r '.version // empty' "$CONF")"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]] || fail "Set a version (e.g. 1.2.3) in $CONF"
  [[ "$tag" == "v$version" ]] || fail "Tag '$tag' does not match the app version (expected 'v$version')"
}

# Without these the release has no update files, or installed apps cannot verify them
check_updater() {
  jq -e '.bundle.createUpdaterArtifacts | . == true or . == "v1Compatible"' "$CONF" >/dev/null ||
    fail "Set bundle.createUpdaterArtifacts to true in $CONF"
  jq -e '(.plugins.updater.pubkey // "") != ""' "$CONF" >/dev/null ||
    fail "Set plugins.updater.pubkey in $CONF (the .pub file from 'pnpm tauri signer generate')"
  jq -e '(.plugins.updater.endpoints // []) | length > 0' "$CONF" >/dev/null ||
    fail "Set plugins.updater.endpoints in $CONF (e.g. https://github.com/<owner>/<repo>/releases/latest/download/latest.json)"
}

# SemVer pre-release = a '-' before any '+build' metadata
is_prerelease() {
  local version="${1#v}"
  if [[ "${version%%+*}" == *-* ]]; then echo true; else echo false; fi
}

main() {
  local prerelease
  resolve_tag "$@"
  [[ -f "$CONF" ]] || fail "$CONF not found"
  check_on_default_branch
  check_version "$TAG"
  check_updater
  prerelease="$(is_prerelease "$TAG")"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      echo "tag=$TAG"
      echo "prerelease=$prerelease"
    } >> "$GITHUB_OUTPUT"
  fi
  echo "OK: $TAG (prerelease=$prerelease)"
}

main "$@"
