#!/usr/bin/env bash
# Package the Linux aarch64 Flutter bundle as Ubuntu Touch tar.gz.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/app"
VERSION_FILE="$ROOT/version"
DIST="$PROJECT/dist"

[[ -f "$PROJECT/pubspec.yaml" ]] || { echo "Missing Gallery project: $PROJECT" >&2; exit 1; }
[[ -f "$VERSION_FILE" ]] || { echo "Missing Gallery version: $VERSION_FILE" >&2; exit 1; }

SEMVER="$(tr -d '[:space:]' < "$VERSION_FILE")"
BUILD_DATE="$(date -u +%y%m%d)"
LABEL="v$SEMVER-$BUILD_DATE"

ARCH="$(uname -m)"
case "$ARCH" in
  aarch64|arm64) ;;
  *)
    echo "Ubuntu Touch packaging expects aarch64 (got $ARCH)." >&2
    exit 1
    ;;
esac

if [[ ! -x "$PROJECT/build/linux/arm64/release/bundle/gallery" ]]; then
  bash "$ROOT/scripts/build-gallery-linux.sh"
fi

BUNDLE="$PROJECT/build/linux/arm64/release/bundle"
mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/gallery"
cp -a "$BUNDLE/." "$STAGE/gallery/"
ICON_SRC=""
for candidate in \
  "$PROJECT/assets/icon/app_icon.png" \
  "$PROJECT/assets/icon/app_icon_light.png" \
  "$BUNDLE/data/flutter_assets/assets/icon/app_icon.png"
do
  if [[ -f "$candidate" ]]; then
    ICON_SRC="$candidate"
    break
  fi
done
if [[ -n "$ICON_SRC" ]]; then
  install -m 644 "$ICON_SRC" "$STAGE/gallery/one.aml.gallery.png"
fi
cat > "$STAGE/gallery/one.aml.gallery.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Gallery
GenericName=Photo library
Comment=Photos and videos in AmL One World
Exec=gallery
Icon=one.aml.gallery
Terminal=false
Categories=Graphics;Photography;
StartupNotify=false
StartupWMClass=gallery
EOF
cat > "$STAGE/gallery/install-launcher.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
BIN="$HERE/gallery"
[[ -x "$BIN" ]] || { echo "gallery binary missing: $BIN" >&2; exit 1; }
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
mkdir -p "$DATA_HOME/applications"
chmod +x "$BIN"
cat > "$DATA_HOME/applications/one.aml.gallery.desktop" <<DESK
[Desktop Entry]
Version=1.0
Type=Application
Name=Gallery
Exec=$BIN
Icon=$HERE/one.aml.gallery.png
Terminal=false
Categories=Graphics;Photography;
StartupWMClass=gallery
DESK
echo "Installed $DATA_HOME/applications/one.aml.gallery.desktop"
EOF
chmod 755 "$STAGE/gallery/install-launcher.sh"
sed -i \
  -e "s|^Exec=.*|Exec=$HOME/apps/Gallery/gallery|" \
  -e "s|^Icon=.*|Icon=$HOME/apps/Gallery/one.aml.gallery.png|" \
  "$STAGE/gallery/one.aml.gallery.desktop"

ARTIFACT="$DIST/gallery-ubuntu-touch-arm64-$LABEL.tar.gz"
rm -f "$ARTIFACT"
tar -C "$STAGE" -czf "$ARTIFACT" gallery
echo "Gallery Ubuntu Touch: $ARTIFACT"
