#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Release aborted: the working tree has uncommitted changes." >&2
  exit 1
fi

latest_tag=""
while IFS= read -r tag; do
  if [[ "$tag" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    latest_tag="$tag"
    break
  fi
done < <(git tag --list "v*" --sort=-version:refname)

if [[ -z "$latest_tag" ]]; then
  latest_tag="v0.0.0"
fi

version="${latest_tag#v}"
IFS=. read -r major minor patch <<< "$version"

printf 'Current version: %s\n\n' "$latest_tag"
printf '%s\n' \
  'Select the release type:' \
  '  1) major' \
  '  2) minor' \
  '  3) patch'
read -r -p "Choice [1-3]: " choice

case "$choice" in
  1 | major)
    major=$((major + 1))
    minor=0
    patch=0
    ;;
  2 | minor)
    minor=$((minor + 1))
    patch=0
    ;;
  3 | patch)
    patch=$((patch + 1))
    ;;
  *)
    echo "Release aborted: choose major, minor, or patch." >&2
    exit 1
    ;;
esac

next_tag="v${major}.${minor}.${patch}"

if git rev-parse --verify --quiet "refs/tags/$next_tag" >/dev/null; then
  echo "Release aborted: tag $next_tag already exists." >&2
  exit 1
fi

printf '\n%s -> %s\n' "$latest_tag" "$next_tag"
read -r -p "Create and push this release tag? [y/N]: " confirmation

case "$confirmation" in
  y | Y | yes | YES)
    ;;
  *)
    echo "Release cancelled."
    exit 0
    ;;
esac

echo "Running tests..."
swift test

git tag -a "$next_tag" -m "Tapirs $next_tag"
git push origin "$next_tag"

echo "Published $next_tag. The GitHub release workflow is now running."
