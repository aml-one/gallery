#!/usr/bin/env bash
# Build Gallery Linux bundle (used by Ubuntu Touch packaging on arm64).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/app"
VERSION_FILE="$ROOT/version"
DIST="$PROJECT/dist"

[[ "$(uname -s)" == "Linux" ]] || { echo "Gallery Linux builds require Linux." >&2; exit 1; }
[[ -f "$PROJECT/pubspec.yaml" ]] || { echo "Missing Gallery project: $PROJECT" >&2; exit 1; }
[[ -f "$VERSION_FILE" ]] || { echo "Missing Gallery version: $VERSION_FILE" >&2; exit 1; }

export PATH="${HOME}/flutter/bin:${PATH}"
command -v flutter >/dev/null || { echo "flutter not found on PATH." >&2; exit 1; }
command -v cmake >/dev/null || { echo "cmake not found." >&2; exit 1; }

SEMVER="$(tr -d '[:space:]' < "$VERSION_FILE")"
[[ "$SEMVER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid Gallery semver: $SEMVER" >&2; exit 1; }
IFS=. read -r MAJOR MINOR PATCH <<< "$SEMVER"
ENCODED=$((10#$MAJOR * 10000 + 10#$MINOR * 100 + 10#$PATCH))
BUILD_NUMBER=$((ENCODED + (2616360 - 10000)))
BUILD_DATE="$(date -u +%y%m%d)"
LABEL="v$SEMVER-$BUILD_DATE"

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) ARCH_SLUG=x64 ;;
  aarch64|arm64) ARCH_SLUG=arm64 ;;
  *) ARCH_SLUG="$ARCH" ;;
esac

cd "$PROJECT"
flutter pub get
flutter build linux --release \
  --build-name "$SEMVER" \
  --build-number "$BUILD_NUMBER" \
  --dart-define="APP_VERSION=$SEMVER" \
  --dart-define="APP_BUILD_DATE=$BUILD_DATE"

BUNDLE="$PROJECT/build/linux/$ARCH_SLUG/release/bundle"
[[ -d "$BUNDLE" ]] || { echo "Missing Flutter Linux bundle: $BUNDLE" >&2; exit 1; }
[[ -x "$BUNDLE/gallery" ]] || { echo "Missing gallery binary in $BUNDLE" >&2; exit 1; }

mkdir -p "$DIST"
echo "Gallery Linux bundle ($ARCH_SLUG): $BUNDLE"
echo "Label $LABEL"
