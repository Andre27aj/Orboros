#!/bin/zsh
# Construit dist/Régie.app pour ce Mac.
# scripts/build.sh public : version à télécharger (Apple Silicon et Intel, signature anonyme) dans dist/public/.
set -euo pipefail
cd "${0:A:h}/.."
VERSION=0.1.0
MODE=${1:-local}
if [[ $MODE == public ]]; then
  # Aucun chemin personnel dans le programme publié.
  swift build -c release --product Regie --arch arm64 --arch x86_64 -Xswiftc -file-prefix-map -Xswiftc "$PWD=."
  BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Regie; A=dist/public/Régie.app; ID=-
else
  swift build -c release --product Regie
  BIN=.build/release/Regie; A=dist/Régie.app
  # Certificat stable : macOS garde les autorisations d'un build à l'autre.
  ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
fi
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp "$BIN" "$A/Contents/MacOS/Regie"; cp Resources/*.svg "$A/Contents/Resources/"
[[ $MODE == public ]] && strip -S -x "$A/Contents/MacOS/Regie"
if [[ design/icone.jpeg -nt Resources/Regie.icns ]]; then
  T=$(mktemp -d); swift scripts/icone.swift design/icone.jpeg "$T/i.png"; mkdir "$T/e.iconset"
  for n in 16 32 128 256 512; do sips -z $n $n "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}.png" >/dev/null; sips -z $((n*2)) $((n*2)) "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}@2x.png" >/dev/null; done
  iconutil -c icns "$T/e.iconset" -o Resources/Regie.icns
fi
cp Resources/Regie.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.ajoaquim.regie</string><key>CFBundleName</key><string>Régie</string><key>CFBundleExecutable</key><string>Regie</string>
<key>CFBundleIconFile</key><string>Regie</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Pour fermer les pages Gemini que l'équipe a ouvertes dans Chrome.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Pour récupérer les images créées par Gemini.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
codesign --force --sign "${ID:--}" "$A"
if [[ $MODE == public ]]; then ditto -c -k --norsrc --noextattr --keepParent "$A" dist/public/Regie.zip; echo "OK dist/public/Regie.zip"; else echo "OK $A"; fi
