#!/bin/zsh
# Construit dist/Équipe.app
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product Equipe
A=dist/Équipe.app; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp .build/release/Equipe "$A/Contents/MacOS/Equipe"; cp Resources/*.svg "$A/Contents/Resources/"
if [[ design/icone.jpeg -nt Resources/Equipe.icns ]]; then
  T=$(mktemp -d); swift scripts/icone.swift design/icone.jpeg "$T/i.png"; mkdir "$T/e.iconset"
  for n in 16 32 128 256 512; do sips -z $n $n "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}.png" >/dev/null; sips -z $((n*2)) $((n*2)) "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}@2x.png" >/dev/null; done
  iconutil -c icns "$T/e.iconset" -o Resources/Equipe.icns
fi
cp Resources/Equipe.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.ajoaquim.equipe</string><key>CFBundleName</key><string>Équipe</string><key>CFBundleExecutable</key><string>Equipe</string>
<key>CFBundleIconFile</key><string>Equipe</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Pour fermer les pages Gemini que l'équipe a ouvertes dans Chrome.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Pour récupérer les images créées par Gemini.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
# Certificat stable : macOS garde les autorisations d'un build à l'autre.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$A"
echo "OK $A"
