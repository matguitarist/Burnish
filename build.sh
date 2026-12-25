#!/bin/zsh
# Builds Burnish and installs it to ~/Applications/Burnish.app.
# Build products live in ~/Library/Developer/Burnish, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
set -euo pipefail
here=${0:A:h}
name="Burnish"
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Signs with your Apple Development certificate (Xcode > Settings > Accounts), else your
# Developer ID one, else ad hoc, which is fine for your own Mac.
# Each certificate is tried on a small file first: one can be listed and still not sign (its
# intermediate certificate is missing, the keychain is locked).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
can_sign() {
  cp /usr/bin/true "$work/probe"
  codesign --force --timestamp=none --sign "$1" "$work/probe" >/dev/null 2>&1
}
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  # The certificate's hash, not its name: two certificates can share a name.
  known=$(security find-identity -v -p codesigning 2>/dev/null || true)
  for kind in "Apple Development" "Developer ID Application"; do
    for hash in $(print -r -- "$known" | grep "\"$kind: " | awk '{print $2}'); do
      if can_sign $hash; then identity=$hash; break 2; fi
      echo "warning: the certificate $hash ($kind) can't sign, trying the next one"
    done
  done
fi
[[ -n "$identity" ]] || identity=-

compile() {
  local result=0
  swift build -c $config --package-path "$here" --scratch-path "$scratch" >"$work/build.log" 2>&1 || result=$?
  # MLX's own graphics code warns about its C++ version.
  grep -E "error|warning|Build complete" "$work/build.log" | grep -vE "^\[|/checkouts/.* warning:" || true
  return $result
}
bin="$scratch/$config/$name"
newer_source() { find "$here/Sources" -name '*.swift' -newer "$bin" | head -1; }
compile || { echo "build failed"; exit 1; }
[[ -x "$bin" ]] || { echo "build failed: no $bin"; exit 1; }
# The build worked, so a binary older than a source only means that nothing had to be linked (a
# branch switch, a comment). Linking it again gives it a new date; if not, something was skipped.
if [[ -n "$(newer_source)" ]]; then
  rm -f "$bin"
  compile || { echo "build failed"; exit 1; }
  [[ -x "$bin" && -z "$(newer_source)" ]] || { echo "build failed: the binary is still older than its sources"; exit 1; }
fi

# Put together beside the build, and installed only once its signature is good.
installed="$HOME/Applications/$name.app"
app="$scratch/stage/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# Package resources (LogKit's viewer strings): Bundle.module finds them in Contents/Resources.
for bundle in "$scratch/$config"/*.bundle(N); do cp -R "$bundle" "$app/Contents/Resources/"; done
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# Translations: Localization/*.xcstrings -> <lang>.lproj/*.strings
for catalog in "$here"/Localization/*.xcstrings(N); do
  xcrun xcstringstool compile "$catalog" --output-directory "$app/Contents/Resources"
done
mkdir -p "$app/Contents/Resources/en.lproj"
# Release notes: What's New shows release-notes/<version>.md the first time a new version opens.
[[ -d "$here/release-notes" ]] && cp -R "$here/release-notes" "$app/Contents/Resources/"
# Clean's models: Models/*.mlpackage -> Resources/*.mlmodelc, each compiled again when it changed.
for model in Clean CleanDrawings; do
  package="$here/Models/$model.mlpackage"
  [[ -d "$package" ]] || { echo "build failed: no Models/$model.mlpackage; run tools/convert_model.py $model"; exit 1; }
  compiled="$scratch/models/$model.mlmodelc"
  if [[ ! -d "$compiled" || -n "$(find "$package" -newer "$compiled" | head -1)" ]]; then
    rm -rf "$compiled"; mkdir -p "$scratch/models"
    # Copied first: the compiler fails when the package and its output are on two disks.
    rm -rf "$scratch/models/$model.mlpackage"; cp -R "$package" "$scratch/models/"
    xcrun coremlcompiler compile "$scratch/models/$model.mlpackage" "$scratch/models" >"$work/model.log" 2>&1 || { cat "$work/model.log"; exit 1; }
    touch "$compiled"
  fi
  cp -R "$compiled" "$app/Contents/Resources/"
done
# Sparkle, for automatic updates.
framework="$scratch/$config/Sparkle.framework"
if [[ -d "$framework" ]]; then
  mkdir -p "$app/Contents/Frameworks"
  ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"
fi
xattr -cr "$app"
sign() {
  local options=(--force --sign "$identity")
  [[ "$identity" == - ]] || options+=(--timestamp=none)
  codesign $options "$@" >"$work/sign.log" 2>&1 && return
  cat "$work/sign.log"
  echo "signing failed with $identity; $installed is unchanged"
  exit 1
}
if [[ -d "$app/Contents/Frameworks/Sparkle.framework" ]]; then sign --deep "$app/Contents/Frameworks/Sparkle.framework"; fi
sign "$app"
codesign --verify --deep --strict "$app" || { echo "the signature doesn't verify; $installed is unchanged"; exit 1; }
mkdir -p "$HOME/Applications"
rm -rf "$installed"
mv "$app" "$installed"
echo "installed $installed (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$installed"
fi
