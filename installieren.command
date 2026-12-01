#!/bin/bash
# Baut die Schnee-App und legt sie in deinen Programme-Ordner.
set -e
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Es fehlen noch Apples Entwickler-Werkzeuge."
  echo "Gleich öffnet sich ein Fenster – klicke dort auf „Installieren“."
  echo "Wenn das fertig ist, starte diese Datei einfach noch einmal."
  xcode-select --install || true
  exit 1
fi

pkill -x Schnee 2>/dev/null || true
echo "Baue Schnee.app …"
rm -rf Schnee.app
mkdir -p Schnee.app/Contents/MacOS
xcrun swiftc -O -swift-version 5 main.swift -o Schnee.app/Contents/MacOS/Schnee -framework Cocoa
cp Info.plist Schnee.app/Contents/Info.plist
codesign --force --sign - Schnee.app >/dev/null 2>&1 || true

rm -rf "$HOME/Applications/Schnee.app"
mkdir -p "$HOME/Applications"
cp -R Schnee.app "$HOME/Applications/"
echo "Fertig! Schnee startet jetzt. (Liegt in ~/Programme bzw. ~/Applications)"
open "$HOME/Applications/Schnee.app"
