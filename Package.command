#!/bin/zsh
# Builds the copies of the game to send to friends: a Mac app and a Windows
# program, each zipped with a short note on getting it running. They land in
# build/dist. Needs Godot 4.8 and its export templates.
#
# The Mac app opens on a friend's Mac without a trip to System Settings when
# it is signed with an Apple Developer ID and notarized by Apple. To do that,
# name the certificate and a notarytool keychain profile:
#
#   POND_SIGN_IDENTITY='Developer ID Application' POND_NOTARY_PROFILE=my-profile ./Package.command
#
# (Make a profile once with: xcrun notarytool store-credentials my-profile)
# Without both, the app is signed for nobody in particular and the note that
# goes with it explains how to open it anyway.
set -u
cd "${0:A:h}" || exit 1
engine="/Applications/Godot.app/Contents/MacOS/Godot"
if [[ ! -x "$engine" ]]; then
  engine="$(command -v godot)" || { echo 'Install Godot 4.8 first.'; exit 1; }
fi
release="$("$engine" --version | cut -d. -f1-3)"
templates="$HOME/Library/Application Support/Godot/export_templates/$release"
if [[ ! -f "$templates/macos.zip" || ! -f "$templates/windows_release_x86_64.exe" ]]; then
  echo "Godot's export templates for $release are missing."
  echo 'Open Godot, choose Editor > Manage Export Templates, then Download and Install.'
  exit 1
fi
# A checkout without Git LFS has text stubs where the sounds should be.
if head -c 40 audio/organ.wav | grep -q 'git-lfs'; then
  echo 'The sound files are Git LFS stubs. Run: git lfs pull'
  exit 1
fi
version="$(sed -n 's/^application\/short_version="\(.*\)"$/\1/p' export_presets.cfg | head -1)"
name='Pond Hockey Championships'
out='build/dist'
mac="$out/$name (Mac)"
win="$out/$name (Windows)"
rm -rf "$out"
mkdir -p "$out/stage" "$mac" "$win" || exit 1

echo "Packaging $name $version"
"$engine" --headless --path . --import >"$out/stage/import.log" 2>&1 || { cat "$out/stage/import.log"; exit 1; }

echo 'Building the Mac app…'
"$engine" --headless --path . --export-release macOS >"$out/stage/mac.log" 2>&1
if [[ ! -f "$out/stage/mac.zip" ]]; then
  cat "$out/stage/mac.log"
  echo 'The Mac build failed.'
  exit 1
fi
ditto -x -k "$out/stage/mac.zip" "$mac" || exit 1
app="$mac/$name.app"
note='packaging/READ ME FIRST (Mac, unsigned).txt'
if [[ -n "${POND_SIGN_IDENTITY:-}" && -n "${POND_NOTARY_PROFILE:-}" ]]; then
  echo 'Signing the Mac app…'
  # Keep whatever the export allowed the app to do.
  codesign -d --entitlements "$out/stage/allowed.plist" --xml "$app" 2>/dev/null
  allowed=()
  [[ -s "$out/stage/allowed.plist" ]] && allowed=(--entitlements "$out/stage/allowed.plist")
  codesign --force --deep --options runtime --timestamp "${allowed[@]}" -s "$POND_SIGN_IDENTITY" "$app" \
    || { echo 'Signing failed.'; exit 1; }
  echo 'Sending it to Apple to be notarized. This takes a few minutes…'
  ditto -c -k --keepParent "$app" "$out/stage/notarize.zip" || exit 1
  xcrun notarytool submit "$out/stage/notarize.zip" --keychain-profile "$POND_NOTARY_PROFILE" --wait \
    >"$out/stage/notary.log" 2>&1
  if ! grep -q 'status: Accepted' "$out/stage/notary.log"; then
    cat "$out/stage/notary.log"
    echo 'Apple did not accept the app.'
    exit 1
  fi
  xcrun stapler staple -q "$app" || { echo 'Could not attach the notarization to the app.'; exit 1; }
  spctl -a -t exec "$app" || { echo 'This Mac still would not open the app.'; exit 1; }
  note='packaging/READ ME FIRST (Mac).txt'
else
  echo 'No Developer ID given: the Mac app will need Open Anyway on a friend'"'"'s Mac.'
fi
codesign --verify --deep --strict "$app" || { echo 'The Mac app is not signed properly.'; exit 1; }
cp "$note" "$mac/READ ME FIRST.txt"
cp art/fonts/OFL.txt "$mac/Barlow License.txt"
cp art/fonts/archivo/OFL.txt "$mac/Archivo License.txt"
ditto -c -k --keepParent "$mac" "$out/Pond-Hockey-Championships-$version-Mac.zip" || exit 1

echo 'Building the Windows program…'
"$engine" --headless --path . --export-release Windows >"$out/stage/windows.log" 2>&1
if [[ ! -f "$win/$name.exe" ]]; then
  cat "$out/stage/windows.log"
  echo 'The Windows build failed.'
  exit 1
fi
cp 'packaging/READ ME FIRST (Windows).txt' "$win/READ ME FIRST.txt"
cp art/fonts/OFL.txt "$win/Barlow License.txt"
cp art/fonts/archivo/OFL.txt "$win/Archivo License.txt"
# Windows wants CRLF line ends in a text file.
perl -pi -e 's/\r?\n/\r\n/' "$win/READ ME FIRST.txt"
(cd "$out" && zip -r -X -q "Pond-Hockey-Championships-$version-Windows.zip" "$name (Windows)") || exit 1

rm -rf "$out/stage"
echo
echo 'Done. Send these to friends:'
ls -lh "$out"/*.zip | awk '{print "  " $5 "  " $9 " " $10 " " $11}'
