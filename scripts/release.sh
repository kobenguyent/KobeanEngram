#!/usr/bin/env bash
set -euo pipefail

# One-command developer release helper.
# Verifies clean git working tree & passing Swift tests, computes the next SemVer via
# scripts/next-version.sh, creates an annotated tag (vX.Y.Z), and pushes to origin
# to trigger the GitHub Actions Release workflow!

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUMP="auto"
EXPLICIT_VERSION=""
DRY_RUN="false"
SKIP_TESTS="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    auto|patch|minor|major) BUMP="$1"; shift ;;
    --bump) BUMP="$2"; shift 2 ;;
    --version) EXPLICIT_VERSION="${2#v}"; shift 2 ;;
    --dry-run) DRY_RUN="true"; shift ;;
    --skip-tests) SKIP_TESTS="true"; shift ;;
    *) echo "Usage: $0 [auto|patch|minor|major] [--version X.Y.Z] [--dry-run] [--skip-tests]" >&2; exit 1 ;;
  esac
done

cd "$ROOT_DIR"

if [[ -n "$(git status --porcelain)" && "$DRY_RUN" != "true" ]]; then
  echo "❌ Working tree has uncommitted changes. Commit or stash before releasing." >&2
  exit 1
fi

if [[ -n "$EXPLICIT_VERSION" ]]; then
  eval "$("$ROOT_DIR/scripts/next-version.sh" --version "$EXPLICIT_VERSION")"
else
  eval "$("$ROOT_DIR/scripts/next-version.sh" --bump "$BUMP")"
fi

if [[ "$SHOULD_RELEASE" != "true" ]]; then
  echo "ℹ️  Skipping release: ${REASON}. Pass 'patch', 'minor', or 'major' to force."
  exit 0
fi

echo "==> Planned Release: ${NEXT_TAG} (bump: ${BUMP_KIND}, prev: ${PREV_TAG:-none}, build: ${BUILD_NUMBER})"
echo ""
"$ROOT_DIR/scripts/next-version.sh" --notes
echo ""

if [[ "$DRY_RUN" == "true" ]]; then
  echo "✅ Dry run complete — no tag created or pushed."
  exit 0
fi

if [[ "$SKIP_TESTS" != "true" ]]; then
  echo "==> Running unit tests before tagging..."
  if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --parallel
  else
    swift test --parallel
  fi
fi

echo "==> Creating annotated tag ${NEXT_TAG}..."
NOTES="$("$ROOT_DIR/scripts/next-version.sh" --notes)"
git tag -a "$NEXT_TAG" -m "Release ${NEXT_TAG}" -m "$NOTES"

echo "==> Pushing branch and tag ${NEXT_TAG} to origin..."
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git push origin "$CURRENT_BRANCH"
git push origin "$NEXT_TAG"

echo ""
echo "🚀 Tag ${NEXT_TAG} pushed! GitHub Actions will build Universal ZIP/DMG artifacts and publish the GitHub Release."
