#!/bin/zsh
# Construit dist/Orboros.app pour ce Mac.
# scripts/build.sh public : version à télécharger (Apple Silicon et Intel, signature anonyme) dans dist/public/.
set -euo pipefail
cd "${0:A:h}/.."
VERSION=0.10.1
MODE=${1:-local}
if [[ $MODE == public ]]; then
  # Aucun chemin personnel dans le programme publié.
  swift build -c release --product Orboros --arch arm64 --arch x86_64 -Xswiftc -file-prefix-map -Xswiftc "$PWD=."
  BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Orboros; A=dist/public/Orboros.app; ID=-
else
  swift build -c release --product Orboros
  BIN=.build/release/Orboros
  # Montée à part puis échangée d'un coup : l'app ouverte n'est pas abîmée et remarque la nouvelle version.
  A=$(mktemp -d "${TMPDIR:-/tmp}/orboros.XXXXXX")/Orboros.app
  # Certificat stable : macOS garde les autorisations d'un build à l'autre.
  ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
fi
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp "$BIN" "$A/Contents/MacOS/Orboros"; cp Resources/*.svg "$A/Contents/Resources/"
[[ $MODE == public ]] && strip -S -x "$A/Contents/MacOS/Orboros"
if [[ design/icone.jpeg -nt Resources/Orboros.icns ]]; then
  T=$(mktemp -d); swift scripts/icone.swift design/icone.jpeg "$T/i.png"; mkdir "$T/e.iconset"
  for n in 16 32 128 256 512; do sips -z $n $n "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}.png" >/dev/null; sips -z $((n*2)) $((n*2)) "$T/i.png" --out "$T/e.iconset/icon_${n}x${n}@2x.png" >/dev/null; done
  iconutil -c icns "$T/e.iconset" -o Resources/Orboros.icns
fi
cp Resources/Orboros.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.ajoaquim.orboros</string><key>CFBundleName</key><string>Orboros</string><key>CFBundleExecutable</key><string>Orboros</string>
<key>CFBundleIconFile</key><string>Orboros</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Pour fermer les pages Gemini que l'équipe a ouvertes dans Chrome.</string>
<key>NSMicrophoneUsageDescription</key><string>Pour dicter tes messages à l'équipe.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Pour écrire ce que tu dictes. Sur ton Mac quand c'est possible.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Pour récupérer les images créées par Gemini.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
codesign --force --sign "${ID:--}" "$A"
if [[ $MODE == public ]]; then ditto -c -k --norsrc --noextattr --keepParent "$A" dist/public/Orboros.zip; swift scripts/signer.swift dist/public/Orboros.zip; echo "OK dist/public/Orboros.zip et sa signature (.sig) : publier les deux"; else
  mkdir -p dist
  swift scripts/echanger.swift "$A" dist/Orboros.app
  echo "OK dist/Orboros.app"
fi
