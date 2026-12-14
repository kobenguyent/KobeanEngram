#!/usr/bin/env bash
set -euo pipefail

# Computes the next semantic release version from git tags & Conventional Commits
# since the last vX.Y.Z tag, and can also emit grouped Markdown release notes.
#
# Usage:
#   ./scripts/next-version.sh [--bump auto|patch|minor|major] [--version X.Y.Z] [--initial 1.0.0]
#   ./scripts/next-version.sh --notes

BUMP_OVERRIDE="auto"
EXPLICIT_VERSION=""
INITIAL_VERSION="1.0.0"
NOTES_ONLY="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bump)
      BUMP_OVERRIDE="$2"
      shift 2
      ;;
    --version)
      EXPLICIT_VERSION="${2#v}"
      shift 2
      ;;
    --initial)
      INITIAL_VERSION="${2#v}"
      shift 2
      ;;
    --notes)
      NOTES_ONLY="true"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

PREV_TAG="$(git tag --merged HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

if [[ "$NOTES_ONLY" == "true" ]]; then
  if [[ -n "$PREV_TAG" ]]; then
    RANGE="${PREV_TAG}..HEAD"
  else
    RANGE="HEAD"
  fi

  FEATURES="$(git log "$RANGE" --pretty=format:'- %s (%h)' --grep='^feat' -E 2>/dev/null || true)"
  FIXES="$(git log "$RANGE" --pretty=format:'- %s (%h)' --grep='^fix' -E 2>/dev/null || true)"
  OTHER="$(git log "$RANGE" --pretty=format:'- %s (%h)' --invert-grep --grep='^(feat|fix)' -E 2>/dev/null | head -n 25 || true)"

  if [[ -n "$FEATURES" ]]; then
    echo "### Features"
    echo "$FEATURES"
    echo ""
  fi
  if [[ -n "$FIXES" ]]; then
    echo "### Fixes"
    echo "$FIXES"
    echo ""
  fi
  if [[ -n "$OTHER" ]]; then
    echo "### Maintenance & Improvements"
    echo "$OTHER"
    echo ""
  fi
  exit 0
fi

emit() {
  printf 'SHOULD_RELEASE=%q\n' "$1"
  printf 'REASON=%q\n' "$2"
  printf 'PREV_TAG=%q\n' "$3"
  printf 'NEXT_TAG=%q\n' "$4"
  printf 'NEXT_VERSION=%q\n' "$5"
  printf 'BUMP_KIND=%q\n' "$6"
  printf 'BUILD_NUMBER=%q\n' "$BUILD_NUMBER"
}

if [[ -n "$EXPLICIT_VERSION" ]]; then
  emit "true" "Explicit version override" "$PREV_TAG" "v${EXPLICIT_VERSION}" "$EXPLICIT_VERSION" "explicit"
  exit 0
fi

HEAD_MSG="$(git log -1 --pretty=%B 2>/dev/null || true)"
if [[ "$BUMP_OVERRIDE" == "auto" ]]; then
  if echo "$HEAD_MSG" | grep -qiE '\[(skip release|no release|release skip)\]'; then
    emit "false" "Commit message contains [skip release]" "$PREV_TAG" "" "" "none"
    exit 0
  fi
fi

EXISTING_HEAD_TAG="$(git tag --points-at HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' | sort -V | tail -n 1 || true)"
if [[ "$BUMP_OVERRIDE" == "auto" && -n "$EXISTING_HEAD_TAG" ]]; then
  emit "false" "HEAD is already tagged with ${EXISTING_HEAD_TAG}" "$EXISTING_HEAD_TAG" "$EXISTING_HEAD_TAG" "${EXISTING_HEAD_TAG#v}" "none"
  exit 0
fi

if [[ -z "$PREV_TAG" ]]; then
  emit "true" "No previous release tag found; starting at v${INITIAL_VERSION}" "" "v${INITIAL_VERSION}" "${INITIAL_VERSION}" "initial"
  exit 0
fi

# Skip automatic release if all changed files since PREV_TAG are documentation-only
CHANGED_FILES="$(git diff --name-only "${PREV_TAG}..HEAD" 2>/dev/null || true)"
if [[ "$BUMP_OVERRIDE" == "auto" ]]; then
  if [[ -z "$CHANGED_FILES" ]]; then
    emit "false" "No changes since ${PREV_TAG}" "$PREV_TAG" "$PREV_TAG" "${PREV_TAG#v}" "none"
    exit 0
  fi
  NON_DOC_FILES="$(echo "$CHANGED_FILES" | grep -vE '^(README\.md|CHANGELOG\.md|LICENSE|docs/|.*\.md$)' || true)"
  if [[ -z "$NON_DOC_FILES" ]]; then
    emit "false" "Only documentation files changed since ${PREV_TAG}" "$PREV_TAG" "$PREV_TAG" "${PREV_TAG#v}" "none"
    exit 0
  fi
fi

BASE_VER="${PREV_TAG#v}"
IFS='.' read -r MAJOR MINOR PATCH <<< "$BASE_VER"
MAJOR="${MAJOR:-1}"
MINOR="${MINOR:-0}"
PATCH="${PATCH:-0}"

if [[ "$BUMP_OVERRIDE" == "auto" ]]; then
  LOG_BODY="$(git log "${PREV_TAG}..HEAD" --pretty=format:'%s%n%b' 2>/dev/null || true)"
  if echo "$LOG_BODY" | grep -qE '(^[a-z]+(\([^)]+\))?!:|BREAKING CHANGE:)'; then
    BUMP="major"
  elif echo "$LOG_BODY" | grep -qE '^feat(\([^)]+\))?:'; then
    BUMP="minor"
  else
    BUMP="patch"
  fi
else
  BUMP="$BUMP_OVERRIDE"
fi

case "$BUMP" in
  major)
    MAJOR=$((MAJOR + 1))
    MINOR=0
    PATCH=0
    ;;
  minor)
    MINOR=$((MINOR + 1))
    PATCH=0
    ;;
  patch)
    PATCH=$((PATCH + 1))
    ;;
  *)
    echo "Invalid bump kind: $BUMP" >&2
    exit 1
    ;;
esac

NEXT_VERSION="${MAJOR}.${MINOR}.${PATCH}"
emit "true" "Computed ${BUMP} bump from ${PREV_TAG}" "$PREV_TAG" "v${NEXT_VERSION}" "$NEXT_VERSION" "$BUMP"
