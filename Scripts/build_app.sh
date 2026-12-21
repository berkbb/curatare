#!/bin/bash
# Apple Silicon (arm64) Curatare.app uygulama paketini oluşturur ve içine
# gömülü Mole motorunu (Contents/Resources/mole + Contents/MacOS/mole) yerleştirir.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Curatare"
# İmza kimliği (varsayılan: "-", ad-hoc). Ör. SIGN_IDENTITY="Developer ID Application: Ad (TAKIM)".
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
VENDOR_MOLE="$ROOT_DIR/Vendor/mole"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/curatare-clang-cache}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-/tmp/curatare-swiftpm-cache}"

echo "▸ Mole motoru kontrol ediliyor…"
if [ ! -x "$VENDOR_MOLE/mole" ]; then
  ./Scripts/update-mole.sh install --dest "$VENDOR_MOLE" --local-seed || ./Scripts/update-mole.sh install --dest "$VENDOR_MOLE"
fi

if [ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  echo "▸ Uygulama simgesi (AppIcon.icns) üretiliyor…"
  xcrun swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" Scripts/make_icon.swift "$ROOT_DIR/Resources/AppIcon.icns"
fi

echo "▸ $APP_NAME derleniyor (arm64)…"
BUILD_ARGS=(--disable-sandbox -c release --arch arm64)
swift build "${BUILD_ARGS[@]}" --product "$APP_NAME"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

# Kestirmeler (App Intents) meta verisi. Derleyici sabit değerleri (*.swiftconstvalues) üretir; Xcode'un derleme sırasında
# yaptığı gibi bunlardan Metadata.appintents paketini appintentsmetadataprocessor oluşturur.
echo "▸ Kestirmeler meta verisi üretiliyor…"
OBJ_DIR="$ROOT_DIR/.build/out/Intermediates.noindex/$APP_NAME.build/Release/$APP_NAME-p.build/Objects-normal/arm64"
INTENTS_DIR="$ROOT_DIR/.build/appintents"
rm -rf "$INTENTS_DIR"
mkdir -p "$INTENTS_DIR"
find "$OBJ_DIR" -maxdepth 1 -name "*.swiftconstvalues" > "$INTENTS_DIR/constvalues.txt" 2>/dev/null || true
if [ ! -s "$INTENTS_DIR/constvalues.txt" ] || [ ! -f "$OBJ_DIR/$APP_NAME.SwiftFileList" ]; then
  echo "⚠ Sabit değer dosyaları bulunamadı ($OBJ_DIR); Kestirmeler meta verisi üretilemedi." >&2
  exit 1
fi
TOOLCHAIN_DIR="$(dirname "$(dirname "$(dirname "$(xcrun --find swiftc)")")")"
MIN_MACOS="$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$ROOT_DIR/Support/Info.plist")"
xcrun appintentsmetadataprocessor \
  --output "$INTENTS_DIR" \
  --toolchain-dir "$TOOLCHAIN_DIR" \
  --module-name "$APP_NAME" \
  --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" \
  --platform-family macOS \
  --deployment-target "$MIN_MACOS" \
  --target-triple "arm64-apple-macos$MIN_MACOS" \
  --source-file-list "$OBJ_DIR/$APP_NAME.SwiftFileList" \
  --swift-const-vals-list "$INTENTS_DIR/constvalues.txt" \
  --force >/dev/null 2>"$INTENTS_DIR/processor.log" || { cat "$INTENTS_DIR/processor.log" >&2; exit 1; }
[ -d "$INTENTS_DIR/Metadata.appintents" ] || { echo "⚠ Metadata.appintents üretilmedi." >&2; cat "$INTENTS_DIR/processor.log" >&2; exit 1; }

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
chmod 755 "$MACOS_DIR/$APP_NAME"
strip -x "$MACOS_DIR/$APP_NAME" 2>/dev/null || true

echo "▸ Gömülü Mole motoru paketleniyor…"
mkdir -p "$RESOURCES_DIR/mole"
cp "$VENDOR_MOLE/mole" "$RESOURCES_DIR/mole/mole"
chmod 755 "$RESOURCES_DIR/mole/mole"
cp -R "$VENDOR_MOLE/bin" "$RESOURCES_DIR/mole/bin"
cp -R "$VENDOR_MOLE/lib" "$RESOURCES_DIR/mole/lib"
ln -sfn "../Resources/mole/mole" "$MACOS_DIR/mole"

if [ -f "$VENDOR_MOLE/LICENSE" ]; then
  cp "$VENDOR_MOLE/LICENSE" "$RESOURCES_DIR/Mole-LICENSE.txt"
fi
if [ -f "$VENDOR_MOLE/SOURCE.txt" ]; then
  cp "$VENDOR_MOLE/SOURCE.txt" "$RESOURCES_DIR/Mole-SOURCE.txt"
fi

echo "▸ Güncelleyici betiği paketleniyor…"
mkdir -p "$RESOURCES_DIR/Scripts"
cp "$ROOT_DIR/Scripts/update-mole.sh" "$RESOURCES_DIR/Scripts/update-mole.sh"
chmod 755 "$RESOURCES_DIR/Scripts/update-mole.sh"

echo "▸ Paket kaynakları ve yerelleştirme dosyaları kopyalanıyor…"
cp "$ROOT_DIR/Support/Info.plist" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
if [ -f "$ROOT_DIR/Resources/InternetAccessPolicy.plist" ]; then
  cp "$ROOT_DIR/Resources/InternetAccessPolicy.plist" "$RESOURCES_DIR/InternetAccessPolicy.plist"
fi
for sound in "$ROOT_DIR/Resources"/*.aif "$ROOT_DIR/Resources"/*.aiff; do
  [ -f "$sound" ] || continue
  cp "$sound" "$RESOURCES_DIR/"
done
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/LICENSE.txt"
cp "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/THIRD_PARTY_NOTICES.md"

for lproj in "$ROOT_DIR/Resources"/*.lproj; do
  [ -d "$lproj" ] || continue
  cp -R "$lproj" "$RESOURCES_DIR/"
done
# Kestirmeler eylemleri yalnızca Takım Kimliği taşıyan bir imzayla pakete girer: macOS, ad-hoc imzalı uygulamanın eylem
# bağlantısını reddeder (eylem Kestirmeler'de görünür ama çalışmaz). Ad-hoc derlemede meta veri üretilir, pakete konmaz.
if [ "$SIGN_IDENTITY" != "-" ]; then
  cp -R "$INTENTS_DIR/Metadata.appintents" "$RESOURCES_DIR/Metadata.appintents"
else
  echo "▸ Kestirmeler eylemleri pakete konmadı: ad-hoc imza (SIGN_IDENTITY ile imzalanınca eklenir)."
fi

if command -v codesign >/dev/null 2>&1; then
  if [ "$SIGN_IDENTITY" = "-" ]; then echo "▸ Ad-hoc kod imzası uygulanıyor…"; else echo "▸ İmzalanıyor: $SIGN_IDENTITY"; fi
  for helper in "$RESOURCES_DIR/mole/bin/analyze-go" "$RESOURCES_DIR/mole/bin/status-go"; do
    if [ -f "$helper" ]; then
      codesign --force --sign "$SIGN_IDENTITY" "$helper"
    fi
  done
  # Sıkılaştırılmış çalışma zamanı (hardened runtime): DYLD_INSERT_LIBRARIES ile kod enjeksiyonunu ve imzasız
  # kitaplık yüklemeyi engeller. Uygulama JIT, eklenti yükleme veya süreç içi Apple Events kullanmadığı için
  # hiçbir istisna yetkisi (entitlement) verilmez.
  codesign --force --options runtime --sign "$SIGN_IDENTITY" "$MACOS_DIR/$APP_NAME"
  codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "✓ Hazır: $APP_BUNDLE"
lipo -info "$MACOS_DIR/$APP_NAME"
