#!/usr/bin/env bash
# Convierte las 26 cinemáticas .avi de Leap of Fate (PC/Steam) a .mp4 (H.264) para Android.
# Uso: ./convert_videos.sh /ruta/a/LeapOfFate  (o /ruta/a/LoF_Data)
set -euo pipefail

TARGET="${1:-.}"
if [ -d "$TARGET/LoF_Data/StreamingAssets/Windows" ]; then
  WINDIR="$TARGET/LoF_Data/StreamingAssets/Windows"
elif [ -d "$TARGET/StreamingAssets/Windows" ]; then
  WINDIR="$TARGET/StreamingAssets/Windows"
elif [ -f "$TARGET/Intro_LoF.avi" ]; then
  WINDIR="$TARGET"
else
  echo "[ERROR] No se encontró LoF_Data/StreamingAssets/Windows en: $TARGET" >&2
  exit 1
fi

command -v ffmpeg >/dev/null 2>&1 || { echo "[ERROR] Instala ffmpeg primero (sudo apt install ffmpeg / brew install ffmpeg)" >&2; exit 1; }

shopt -s nullglob
files=("$WINDIR"/*.avi)
echo "Convirtiendo ${#files[@]} vídeos .avi -> .mp4 en: $WINDIR"
i=0
for f in "${files[@]}"; do
  i=$((i + 1))
  out="${f%.avi}.mp4"
  echo "[$i/${#files[@]}] $(basename "$f") -> $(basename "$out")"
  ffmpeg -y -v error -i "$f" -an -c:v libx264 -profile:v main -pix_fmt yuv420p -crf 22 -preset fast -movflags +faststart "$out"
done

echo "¡Listo! Copia LoF_Data a tu dispositivo Android (puedes omitir los .avi para ahorrar ~666 MB)."
