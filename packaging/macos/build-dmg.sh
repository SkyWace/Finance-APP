#!/usr/bin/env bash
# Construit l'application macOS de FinanceApp (FinanceApp.app dans un .dmg) avec jpackage.
# A lancer sur un Mac (jpackage ne produit que des paquets pour le systeme sur lequel il
# s'execute) : le paquet vise le processeur de la machine (Apple Silicon ou Intel).
#   packaging/macos/build-dmg.sh             # compile puis produit le .dmg
#   SKIP_BUILD=1 packaging/macos/build-dmg.sh
# Prerequis : JDK 21+ (jpackage, jlink), Maven. Le runtime Java est embarque : l'utilisateur
# n'a rien a installer. Les donnees restent dans ~/Library/Application Support/financeapp.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET="$ROOT/financeapp-desktop/target"
NAME="$(grep '^app.name=' "$ROOT/financeapp-desktop/src/main/resources/application.properties" | cut -d= -f2 | tr -d '[:space:]')"
VERSION="$(sed -n 's:.*<version>\(.*\)</version>.*:\1:p' "$ROOT/pom.xml" | head -1 | sed 's/-SNAPSHOT//')"
case "$(uname -m)" in
  arm64) ARCH="apple-silicon" ;;
  *) ARCH="intel" ;;
esac
# macOS exige un numero de version de paquet dont le premier nombre est au moins 1 :
# 0.4.2 devient 1.4.2 pour le Finder ; l'application affiche sa vraie version (Parametres).
MAJOR="${VERSION%%.*}"
BUNDLE_VERSION="$VERSION"
if [ "$MAJOR" = "0" ]; then
  BUNDLE_VERSION="1.${VERSION#*.}"
fi
echo "==> $NAME $VERSION ($ARCH, version du paquet $BUNDLE_VERSION)"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  (cd "$ROOT" && mvn -B -q package -DskipTests)
fi

rm -rf "$TARGET/jpackage-input" "$TARGET/jpackage-runtime" "$TARGET/installer"
mkdir -p "$TARGET/jpackage-input" "$TARGET/installer"
cp "$TARGET/financeapp-desktop.jar" "$TARGET/jpackage-input/"
cp -r "$TARGET/lib" "$TARGET/jpackage-input/"

# Runtime Java minimal (memes modules que sous Windows)
jlink --add-modules "$(tr -d '[:space:]' < "$ROOT/packaging/jlink-modules.txt")" \
  --strip-debug --no-header-files --no-man-pages --compress=zip-6 \
  --output "$TARGET/jpackage-runtime"

jpackage --type dmg --name "$NAME" --app-version "$BUNDLE_VERSION" --vendor "$NAME" \
  --description "Gestion financiere personnelle locale" \
  --copyright "FinanceApp" \
  --input "$TARGET/jpackage-input" --main-jar financeapp-desktop.jar \
  --main-class com.financeapp.desktop.Launcher \
  --runtime-image "$TARGET/jpackage-runtime" \
  --icon "$ROOT/packaging/macos/financeapp.icns" \
  --mac-package-identifier com.financeapp.desktop \
  --mac-package-name "$NAME" \
  --java-options "-Dfile.encoding=UTF-8" --java-options "-Xmx1g" \
  --dest "$TARGET/installer"

# Nom explicite : version reelle et processeur vise
mv "$TARGET/installer/$NAME-$BUNDLE_VERSION.dmg" "$TARGET/installer/$NAME-$VERSION-mac-$ARCH.dmg"
ls -la "$TARGET/installer"
