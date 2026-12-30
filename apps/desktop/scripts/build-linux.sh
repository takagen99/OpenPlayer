#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
cd "$root"
# Debian's name for this machine (amd64, arm64) and linuxdeploy's build for it.
arch=$(dpkg --print-architecture)
case "$arch" in
  amd64)
    linuxdeploy=linuxdeploy-x86_64.AppImage
    linuxdeploy_sha256=c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d
    ;;
  arm64)
    linuxdeploy=linuxdeploy-aarch64.AppImage
    linuxdeploy_sha256=620095110d693282b8ebeb244a95b5e911cf8f65f76c88b4b47d16ae6346fcff
    ;;
  *)
    echo "build-linux.sh: no package build for $arch (amd64 and arm64 only)" >&2
    exit 1
    ;;
esac
cargo build --release --locked --bin openplayer-desktop --bin openplayer-mcp
metadata=$(cargo metadata --no-deps --format-version=1)
target=$(jq -r '.target_directory' <<< "$metadata")
version=$(jq -r '.packages[] | select(.name=="openplayer-desktop") | .version' <<< "$metadata")
stem="OpenPlayer_$version"
bundle="$target/release/bundle"
mkdir -p "$bundle/deb" "$bundle/appimage"
work=$(mktemp -d "$bundle/linux-XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
tree="$work/deb"
desktop=dev.openplayer.app.desktop
mime=dev.openplayer.plugin.xml
icon=apps/desktop/native/icons/128x128.png
install -Dm755 "$target/release/openplayer-mcp" "$tree/usr/bin/openplayer-mcp"
install -Dm755 "$target/release/openplayer-desktop" "$tree/usr/bin/openplayer-desktop"
install -Dm644 "$icon" "$tree/usr/share/icons/hicolor/128x128/apps/openplayer.png"
install -Dm644 LICENSE "$tree/usr/share/doc/open-player/copyright"
install -Dm644 NOTICE "$tree/usr/share/doc/open-player/NOTICE"
install -Dm644 "apps/desktop/native/$desktop" "$tree/usr/share/applications/$desktop"
install -Dm644 "apps/desktop/native/$mime" "$tree/usr/share/mime/packages/$mime"
desktop-file-validate "$tree/usr/share/applications/$desktop"
mkdir "$tree/DEBIAN"
cat > "$tree/DEBIAN/control" <<CONTROL
Package: open-player
Version: $version
Architecture: $arch
Maintainer: AreChen <AreChen@users.noreply.github.com>
Section: video
Priority: optional
Depends: bubblewrap (>= 0.8.0), libmpv2, libxkbcommon-x11-0, libxkbcommon0, libwayland-client0, libxcb1, libvulkan1, libfontconfig1, libssl3t64 | libssl3, pkexec
Description: Native desktop media player built with Rust, GPUI Fast and libmpv
CONTROL
dpkg-deb --root-owner-group --build "$tree" "$bundle/deb/$stem"_"$arch".deb
tool="$work/linuxdeploy"
curl --fail --location --retry 3 -o "$tool" \
  "https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/$linuxdeploy"
echo "$linuxdeploy_sha256  $tool" | sha256sum --check --status
chmod +x "$tool"
export APPIMAGE_EXTRACT_AND_RUN=1
export OUTPUT="$bundle/appimage/$stem"_"$arch".AppImage
appdir="$work/AppDir"
install -Dm644 "$tree/usr/share/mime/packages/$mime" "$appdir/usr/share/mime/packages/$mime"
install -Dm755 "$target/release/openplayer-mcp" "$appdir/usr/bin/openplayer-mcp"
install -Dm644 "$tree/usr/share/doc/open-player/copyright" "$appdir/usr/share/doc/open-player/copyright"
install -Dm644 "$tree/usr/share/doc/open-player/NOTICE" "$appdir/usr/share/doc/open-player/NOTICE"
runtime="${OPENPLAYER_APPIMAGE_RUNTIME:-$work/runtime}"
if [[ -z "${OPENPLAYER_APPIMAGE_RUNTIME:-}" ]]; then
  bash apps/desktop/scripts/build-media-runtime.sh "$runtime"
fi
LD_LIBRARY_PATH="$runtime/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
  "$tool" --appdir "$appdir" --library "$runtime/lib/libmpv.so.2" --executable "$target/release/openplayer-desktop" \
  --desktop-file "$tree/usr/share/applications/$desktop" --icon-file "$tree/usr/share/icons/hicolor/128x128/apps/openplayer.png" --output appimage
test -f "$appdir/usr/lib/libavcodec.so.63"
test -f "$appdir/usr/lib/libplacebo.so.387"
LD_LIBRARY_PATH="$appdir/usr/lib" python3 apps/desktop/scripts/check-media-runtime.py "$appdir/usr/lib/libmpv.so.2"
test -s "$OUTPUT"
