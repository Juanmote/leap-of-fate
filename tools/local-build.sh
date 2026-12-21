#!/bin/bash
# Compilación local rápida en Docker (VM Linux) manteniendo caché Library/ y Gradle.
# Variables requeridas: UNITY_EMAIL, UNITY_PASSWORD, MOD_KEYSTORE_B64, MOD_KEYSTORE_PASSWORD
# Modo launcher sin copyright (Split Binary APK + OBB): exportar LOF_GENERIC=1
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${WORK_DIR:-/tmp/lof_work}"
PROJ_DIR="$WORK_DIR/UnityProject"
BUILD_DIR="$WORK_DIR/build"
LOGS_DIR="$WORK_DIR/logs"
APK_VERSION="${APK_VERSION:-1}"
APK_VERSION_NAME="${APK_VERSION_NAME:-1.0.0}"
LOF_GENERIC="${LOF_GENERIC:-0}"
UNITY_IMAGE="${UNITY_IMAGE:-unityci/editor:ubuntu-2021.3.45f1-android-3}"

mkdir -p "$BUILD_DIR" "$LOGS_DIR" "$PROJ_DIR/Assets/Editor" "$PROJ_DIR/Assets/Plugins/Android" /tmp/gradle_cache/init.d

# En modo genérico (launcher sin copyright), apartar temporalmente los bancos FMOD y vídeos de StreamingAssets
STASH_DIR="$WORK_DIR/streaming_stash"
restore_streaming() {
  if [ -d "$STASH_DIR" ]; then
    [ -f "$STASH_DIR/Master Bank.bank" ] && mv -f "$STASH_DIR/Master Bank.bank" "$PROJ_DIR/Assets/StreamingAssets/"
    [ -f "$STASH_DIR/Master Bank.bank.meta" ] && mv -f "$STASH_DIR/Master Bank.bank.meta" "$PROJ_DIR/Assets/StreamingAssets/"
    [ -f "$STASH_DIR/Master Bank.strings.bank" ] && mv -f "$STASH_DIR/Master Bank.strings.bank" "$PROJ_DIR/Assets/StreamingAssets/"
    [ -f "$STASH_DIR/Master Bank.strings.bank.meta" ] && mv -f "$STASH_DIR/Master Bank.strings.bank.meta" "$PROJ_DIR/Assets/StreamingAssets/"
    [ -d "$STASH_DIR/Windows" ] && mv -f "$STASH_DIR/Windows" "$PROJ_DIR/Assets/StreamingAssets/"
    [ -f "$STASH_DIR/Windows.meta" ] && mv -f "$STASH_DIR/Windows.meta" "$PROJ_DIR/Assets/StreamingAssets/"
    rmdir "$STASH_DIR" 2>/dev/null || true
  fi
}
trap restore_streaming EXIT

# 1. Aplicar parches idempotentes y copiar BuildAndroid.cs + AndroidManifest / launcher
bash "$REPO_DIR/tools/parches.sh" "$PROJ_DIR" "$LOGS_DIR"
cp "$REPO_DIR/tools/BuildAndroid.cs" "$PROJ_DIR/Assets/Editor/BuildAndroid.cs"

if [ "$LOF_GENERIC" = "1" ]; then
  echo "[LOF-BUILD] Configurando modo APK genérica (LOF_GENERIC=1)..."
  mkdir -p "$PROJ_DIR/Assets/Scripts/PortAndroid" "$STASH_DIR"
  cp "$REPO_DIR/tools/generica/LoFBoot.cs" "$PROJ_DIR/Assets/Scripts/PortAndroid/LoFBoot.cs"
  cp "$REPO_DIR/tools/generica/LoFSetupActivity.java" "$PROJ_DIR/Assets/Plugins/Android/LoFSetupActivity.java"
  cp "$REPO_DIR/tools/generica/LoFObbBuilder.java" "$PROJ_DIR/Assets/Plugins/Android/LoFObbBuilder.java"
  cp "$REPO_DIR/tools/generica/AndroidManifest.xml" "$PROJ_DIR/Assets/Plugins/Android/AndroidManifest.xml"
  for item in "Master Bank.bank" "Master Bank.bank.meta" "Master Bank.strings.bank" "Master Bank.strings.bank.meta" "Windows" "Windows.meta"; do
    if [ -e "$PROJ_DIR/Assets/StreamingAssets/$item" ]; then
      mv -f "$PROJ_DIR/Assets/StreamingAssets/$item" "$STASH_DIR/"
    fi
  done
else
  rm -f "$PROJ_DIR/Assets/Scripts/PortAndroid/LoFBoot.cs" \
        "$PROJ_DIR/Assets/Scripts/PortAndroid/LoFBoot.cs.meta" \
        "$PROJ_DIR/Assets/Plugins/Android/LoFSetupActivity.java" \
        "$PROJ_DIR/Assets/Plugins/Android/LoFSetupActivity.java.meta" \
        "$PROJ_DIR/Assets/Plugins/Android/LoFObbBuilder.java" \
        "$PROJ_DIR/Assets/Plugins/Android/LoFObbBuilder.java.meta"
  cp "$REPO_DIR/tools/AndroidManifest-full.xml" "$PROJ_DIR/Assets/Plugins/Android/AndroidManifest.xml"
fi

# 2. Preparar keystore temporal dentro de $BUILD_DIR (se borra al terminar)
KS_HOST="$BUILD_DIR/release.keystore"
printf "%s" "$MOD_KEYSTORE_B64" | tr -d " \r\n" | base64 -d > "$KS_HOST"
chmod 600 "$KS_HOST"

# 3. Compilar en Docker con caché persistente de Library y Gradle
rm -f "$BUILD_DIR/LeapOfFate.apk" "$BUILD_DIR/LeapOfFate.main.obb"
docker run --rm \
  -v "$WORK_DIR:/work" \
  -v "$REPO_DIR/tools:/tools:ro" \
  -v "/tmp/gradle_cache:/root/.gradle" \
  -w /work \
  -e UNITY_EMAIL="$UNITY_EMAIL" \
  -e UNITY_PASSWORD="$UNITY_PASSWORD" \
  -e ANDROID_KEYSTORE_PATH="/work/build/release.keystore" \
  -e ANDROID_KEYSTORE_PASS="$MOD_KEYSTORE_PASSWORD" \
  -e ANDROID_KEY_ALIAS="mod" \
  -e APK_VERSION="$APK_VERSION" \
  -e APK_VERSION_NAME="$APK_VERSION_NAME" \
  -e LOF_GENERIC="$LOF_GENERIC" \
  "$UNITY_IMAGE" \
  bash -c '
    cleanup_ks() { rm -f /work/build/release.keystore; }
    trap cleanup_ks EXIT
    export PATH="/opt/unity/Editor/Data/PlaybackEngines/AndroidPlayer/OpenJDK/bin:$PATH"
    bash /tools/unity-run.sh
  '

ls -lh "$BUILD_DIR"/LeapOfFate*
if [ "$LOF_GENERIC" != "1" ]; then
  python3 "$REPO_DIR/tools/audit_apk.py" "$BUILD_DIR/LeapOfFate.apk"
fi
