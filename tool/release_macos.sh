#!/bin/bash
# Compile la version macOS d'un tag et la dépose dans sa release GitHub.
#   tool/release_macos.sh v0.3.0              compile et dépose
#   tool/release_macos.sh v0.3.0 --sans-envoi compile seulement
set -euo pipefail
export LANG=en_US.UTF-8
repo=Methode-dev/Filiation
tag=${1:?Indiquez le tag, par exemple v0.3.0}
cd "$(dirname "$0")/.."
git rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "Le tag $tag n'existe pas ici."; exit 1; }

# Copie propre du tag : les modifications en cours ne partent pas dans l'archive.
tmp=$(mktemp -d)
trap 'git worktree remove --force "$tmp/src" 2>/dev/null || true; rm -rf "$tmp"' EXIT
git worktree add -q --detach "$tmp/src" "$tag"
out="$PWD/build/release/$tag"
mkdir -p "$out"
(
  cd "$tmp/src"
  flutter pub get >/dev/null
  flutter build macos --release
)
app="$tmp/src/build/macos/Build/Products/Release/Filiation.app"
# Info.plist n'accepte que des chiffres : « 1.0.0-rc.1 » y devient « 1.0.0.1 ».
short=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
version=$(sed -nE 's/^version: ([^+ ]+).*/\1/p' "$tmp/src/pubspec.yaml")
grep -aqF "$version" "$app/Contents/Frameworks/App.framework/Versions/A/App" || { echo "Le programme compilé ne porte pas la version $version."; exit 1; }
[ "$short" = "$(echo "$version" | tr -cd '0-9.' | tr -s .)" ] || { echo "Info.plist porte $short, l'application $version."; exit 1; }
[ "v$version" = "$tag" ] || { echo "L'application porte la version $version, pas $tag."; exit 1; }
archs=$(lipo -archs "$app/Contents/MacOS/Filiation")
[[ $archs == *x86_64* && $archs == *arm64* ]] || { echo "Architectures incomplètes : $archs"; exit 1; }
codesign --verify --deep "$app"
zip="$out/Filiation-macos.zip"
ditto -c -k --keepParent "$app" "$zip"
echo "Archive prête : $zip ($archs)"

[ "${2:-}" = --sans-envoi ] && exit 0
if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  gh release upload "$tag" "$zip" --repo "$repo" --clobber
  echo "Déposée dans https://github.com/$repo/releases/tag/$tag"
else
  echo "gh n'est pas connecté : glissez l'archive dans la page qui s'ouvre, puis « Update release »."
  open -R "$zip"
  open "https://github.com/$repo/releases/edit/$tag"
fi
