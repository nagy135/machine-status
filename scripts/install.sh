#!/bin/bash
# Builds Machine Status, installs it in Applications and opens it.
set -euo pipefail

cd "$(dirname "$0")/.."
identifier=io.github.nagy135.machine-status
applications=/Applications
if [[ ! -w "$applications" ]]; then
    applications="$HOME/Applications"
    mkdir -p "$applications"
fi
app="$applications/Machine Status.app"
if [[ -e "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$identifier" ]]; then
    echo "Refusing to overwrite an unrelated app at $app" >&2
    exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
contents="$stage/Machine Status.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"

(swift scripts/icon.swift "$stage/icon.iconset" && iconutil -c icns "$stage/icon.iconset" -o "$contents/Resources/icon.icns") &
icon=$!
swift build -c release
wait "$icon"
install -m 755 "$(swift build -c release --show-bin-path)/machine-status" "$contents/MacOS/machine-status"

plist="$contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string "$identifier" "$plist"
plutil -insert CFBundleName -string "Machine Status" "$plist"
plutil -insert CFBundleExecutable -string machine-status "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleShortVersionString -string 0.1.0 "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert CFBundleIconFile -string icon "$plist"
plutil -insert LSMinimumSystemVersion -string 14.0 "$plist"
plutil -insert LSUIElement -bool true "$plist"
plutil -insert LSMultipleInstancesProhibited -bool true "$plist"
codesign --force --sign - "$stage/Machine Status.app"

pattern="^$app/Contents/MacOS/machine-status\$"
if pgrep -u "$(id -u)" -f "$pattern" >/dev/null; then
    pkill -u "$(id -u)" -f "$pattern"
    while pgrep -u "$(id -u)" -f "$pattern" >/dev/null; do sleep 0.1; done
fi
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
ditto "$stage/Machine Status.app" "$app"
codesign --verify --strict "$app"
open -g "$app"
echo "Installed $app"
