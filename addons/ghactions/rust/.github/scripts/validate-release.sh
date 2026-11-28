#!/usr/bin/env bash
# Checks a release before anything is published and works out which packages still need publishing.
# Locally, before tagging (after `git fetch`):  bash .github/scripts/validate-release.sh v1.2.3
# In CI the tag is the ref the workflow runs on.
# CRATES_PUBLISH_MODE: oidc (default, Trusted Publishing) or token (only for a crate's first publish).
# DEFAULT_BRANCH: branch the tagged commit must be on (default: main).
set -euo pipefail

fail() { echo "::error::$*"; exit 1; }

if [[ -n "${GITHUB_ACTIONS:-}" && "${GITHUB_REF_TYPE:-}" != tag ]]; then
  fail "Run this workflow on a tag (pick it under 'Use workflow from'), not '${GITHUB_REF_NAME:-}'"
fi
tag="${1:-${GITHUB_REF_NAME:-}}"
[[ -n "$tag" ]] || fail "Usage: $0 <tag> (e.g. v1.2.3)"

mode="${CRATES_PUBLISH_MODE:-oidc}"
case "$mode" in
  oidc | token) ;;
  *) fail "CRATES_PUBLISH_MODE must be oidc or token (got: $mode)" ;;
esac

# Only reviewed code gets published: the commit must already be on the default branch
branch="${DEFAULT_BRANCH:-main}"
git merge-base --is-ancestor HEAD "origin/$branch" 2>/dev/null ||
  fail "$(git rev-parse --short HEAD) is not on origin/$branch (merge first; locally run git fetch)"

# Packages publishable to crates.io (publish = false is skipped)
pkgs="$(cargo metadata --format-version 1 --no-deps --locked | jq -c \
  '[.packages[] | select(.publish == null or (.publish | index("crates-io")))
    | {name, version, ok: (.description != null and (.license != null or .license_file != null))}]')"
mapfile -t names < <(jq -r '.[].name' <<< "$pkgs")
mapfile -t versions < <(jq -r 'map(.version) | unique | .[]' <<< "$pkgs")

(( ${#names[@]} > 0 )) || fail "No publishable packages found"
(( ${#versions[@]} == 1 )) ||
  fail "Publishable packages must share one version: $(jq -r 'map("\(.name)@\(.version)") | join(", ")' <<< "$pkgs"). For independent versions use release-plz."
version="${versions[0]}"
[[ "$tag" == "v$version" ]] || fail "Tag '$tag' does not match Cargo version (expected 'v$version')"

# crates.io rejects these server-side, so a dry run would not catch them
incomplete="$(jq -r 'map(select(.ok | not) | .name) | join(", ")' <<< "$pkgs")"
[[ -z "$incomplete" ]] || fail "Missing description or license/license-file in: $incomplete"

# Skip versions already on crates.io (safe re-runs), and stop early on new crates,
# which Trusted Publishing cannot create.
crates_io_status() {
  curl -sS -o /dev/null -w '%{http_code}' \
    -A "release-workflow (github.com/${GITHUB_REPOSITORY:-local})" \
    "https://crates.io/api/v1/crates/$1"
}
todo=()
new=()
for name in "${names[@]}"; do
  status="$(crates_io_status "$name/$version")"
  case "$status" in
    200) echo "$name@$version is already on crates.io, skipping"; continue ;;
    404) ;;
    *) fail "crates.io returned HTTP $status for '$name/$version'" ;;
  esac
  status="$(crates_io_status "$name")"
  case "$status" in
    200) ;;
    404) new+=("$name") ;;
    *) fail "crates.io returned HTTP $status for '$name'" ;;
  esac
  todo+=("$name")
done

if [[ "$mode" == oidc ]] && (( ${#new[@]} > 0 )); then
  fail "New crates: ${new[*]}. Trusted Publishing cannot create crates: release once with repository variable CRATES_PUBLISH_MODE=token (secret CRATES_IO_TOKEN in environment 'publish'), then add a Trusted Publisher and remove both."
fi
if [[ "$mode" == token ]] && (( ${#new[@]} == 0 )); then
  echo "::warning::CRATES_PUBLISH_MODE=token but no new crates: remove the variable and secret CRATES_IO_TOKEN (and revoke the token) to use Trusted Publishing"
fi

# Packaging problems surface here, before any crate is uploaded
if (( ${#todo[@]} > 0 )); then
  args=(publish --dry-run --locked)
  for name in "${todo[@]}"; do
    args+=(--package "$name")
  done
  cargo "${args[@]}" || fail "cargo publish --dry-run failed"
fi

# SemVer pre-release = a '-' before any '+build' metadata
prerelease=false
if [[ "${version%%+*}" == *-* ]]; then prerelease=true; fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "tag=$tag"
    echo "prerelease=$prerelease"
    echo "mode=$mode"
    echo "packages=${todo[*]}"
  } >> "$GITHUB_OUTPUT"
fi
echo "OK: $tag (mode=$mode, prerelease=$prerelease) publish: ${todo[*]:-nothing}"
