#!/usr/bin/env bash
# Checks a release before anything is published and works out which packages still need publishing.
# Locally, before tagging (after `git fetch`):  bash .github/scripts/validate-release.sh v1.2.3
# In CI the tag is the ref the workflow runs on.
# CRATES_PUBLISH_MODE: oidc (default, Trusted Publishing) or token (only for a crate's first publish).
# DEFAULT_BRANCH: branch the tagged commit must be on (default: main).
set -euo pipefail

# Set by the functions below. They are not called in $(...), so fail's message reaches the log.
TAG=
MODE=
VERSION=
PKGS=
NAMES=()
TODO=()
NEW=()

fail() { echo "::error::$*"; exit 1; }

resolve_tag() {
  if [[ -n "${GITHUB_ACTIONS:-}" && "${GITHUB_REF_TYPE:-}" != tag ]]; then
    fail "Run this workflow on a tag (pick it under 'Use workflow from'), not '${GITHUB_REF_NAME:-}'"
  fi
  TAG="${1:-${GITHUB_REF_NAME:-}}"
  [[ -n "$TAG" ]] || fail "Usage: $0 <tag> (e.g. v1.2.3)"
}

resolve_mode() {
  MODE="${CRATES_PUBLISH_MODE:-oidc}"
  case "$MODE" in
    oidc | token) ;;
    *) fail "CRATES_PUBLISH_MODE must be oidc or token (got: $MODE)" ;;
  esac
}

# Only reviewed code gets published: the commit must already be on the default branch
check_on_default_branch() {
  local branch="${DEFAULT_BRANCH:-main}"
  git merge-base --is-ancestor HEAD "origin/$branch" 2>/dev/null ||
    fail "$(git rev-parse --short HEAD) is not on origin/$branch (merge first; locally run git fetch)"
}

# Packages publishable to crates.io (publish = false is skipped), sharing one version
load_packages() {
  local versions
  PKGS="$(cargo metadata --format-version 1 --no-deps --locked | jq -c \
    '[.packages[] | select(.publish == null or (.publish | index("crates-io")))
      | {name, version, ok: (.description != null and (.license != null or .license_file != null))}]')"
  mapfile -t NAMES < <(jq -r '.[].name' <<< "$PKGS")
  mapfile -t versions < <(jq -r 'map(.version) | unique | .[]' <<< "$PKGS")

  (( ${#NAMES[@]} > 0 )) || fail "No publishable packages found"
  (( ${#versions[@]} == 1 )) ||
    fail "Publishable packages must share one version: $(jq -r 'map("\(.name)@\(.version)") | join(", ")' <<< "$PKGS"). For independent versions use release-plz."
  VERSION="${versions[0]}"
}

check_tag_matches_version() {
  [[ "$TAG" == "v$VERSION" ]] || fail "Tag '$TAG' does not match Cargo version (expected 'v$VERSION')"
}

# crates.io rejects these server-side, so a dry run would not catch them
check_metadata_complete() {
  local incomplete
  incomplete="$(jq -r 'map(select(.ok | not) | .name) | join(", ")' <<< "$PKGS")"
  [[ -z "$incomplete" ]] || fail "Missing description or license/license-file in: $incomplete"
}

crates_io_status() {
  curl -sS -o /dev/null -w '%{http_code}' \
    -A "release-workflow (github.com/${GITHUB_REPOSITORY:-local})" \
    "https://crates.io/api/v1/crates/$1"
}

# Skip versions already on crates.io (safe re-runs), and note new crates,
# which Trusted Publishing cannot create.
find_unpublished() {
  local name status
  for name in "${NAMES[@]}"; do
    status="$(crates_io_status "$name/$VERSION")"
    case "$status" in
      200) echo "$name@$VERSION is already on crates.io, skipping"; continue ;;
      404) ;;
      *) fail "crates.io returned HTTP $status for '$name/$VERSION'" ;;
    esac
    status="$(crates_io_status "$name")"
    case "$status" in
      200) ;;
      404) NEW+=("$name") ;;
      *) fail "crates.io returned HTTP $status for '$name'" ;;
    esac
    TODO+=("$name")
  done
}

check_publish_mode() {
  if [[ "$MODE" == oidc ]] && (( ${#NEW[@]} > 0 )); then
    fail "New crates: ${NEW[*]}. Trusted Publishing cannot create crates: release once with repository variable CRATES_PUBLISH_MODE=token (secret CRATES_IO_TOKEN in environment 'publish'), then add a Trusted Publisher and remove both."
  fi
  if [[ "$MODE" == token ]] && (( ${#NEW[@]} == 0 )); then
    echo "::warning::CRATES_PUBLISH_MODE=token but no new crates: remove the variable and secret CRATES_IO_TOKEN (and revoke the token) to use Trusted Publishing"
  fi
}

# Packaging problems surface here, before any crate is uploaded
dry_run_publish() {
  (( ${#TODO[@]} > 0 )) || return 0
  local args=(publish --dry-run --locked) name
  for name in "${TODO[@]}"; do
    args+=(--package "$name")
  done
  cargo "${args[@]}" || fail "cargo publish --dry-run failed"
}

# SemVer pre-release = a '-' before any '+build' metadata
is_prerelease() {
  if [[ "${VERSION%%+*}" == *-* ]]; then echo true; else echo false; fi
}

main() {
  local prerelease
  resolve_tag "$@"
  resolve_mode
  check_on_default_branch
  load_packages
  check_tag_matches_version
  check_metadata_complete
  find_unpublished
  check_publish_mode
  dry_run_publish
  prerelease="$(is_prerelease)"

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
      echo "tag=$TAG"
      echo "prerelease=$prerelease"
      echo "mode=$MODE"
      echo "packages=${TODO[*]}"
    } >> "$GITHUB_OUTPUT"
  fi
  echo "OK: $TAG (mode=$MODE, prerelease=$prerelease) publish: ${TODO[*]:-nothing}"
}

main "$@"
