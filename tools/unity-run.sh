#!/bin/bash
# Se ejecuta dentro del contenedor unityci/editor.
# Activa una licencia Unity Personal, compila y devuelve la licencia al salir.
LC=/opt/unity/Editor/Data/Resources/Licensing/Client/Unity.Licensing.Client
mkdir -p /work/logs
A=/work/logs/unity-activate.log

if [ -x "$LC" ] && "$LC" --help 2>&1 | grep -q -- '--include-personal'; then
  echo "Activando con el cliente de licencias" | tee $A
  "$LC" --activate-all --include-personal --username "$UNITY_EMAIL" --password "$UNITY_PASSWORD" >> $A 2>&1
  return_license() {
    unity-editor -batchmode -nographics -quit -returnlicense -username "$UNITY_EMAIL" -password "$UNITY_PASSWORD" \
      -projectPath /work/UnityProject -logFile /work/logs/unity-return.log > /dev/null 2>&1 || true
    grep -iE "return|seat|licen" /work/logs/unity-return.log | tail -15 >> $A; rm -f /work/logs/unity-return.log
  }
else
  echo "Activando a través del editor" | tee $A
  unity-editor -batchmode -nographics -quit -username "$UNITY_EMAIL" -password "$UNITY_PASSWORD" -logFile - >> $A 2>&1
  return_license() { unity-editor -batchmode -nographics -quit -returnlicense -username "$UNITY_EMAIL" -password "$UNITY_PASSWORD" -logFile - >> $A 2>&1 || true; }
fi
trap return_license EXIT

grep -iE "licen|serial|entitlement|activat|token|error" $A | grep -vi password | sed "s/${UNITY_EMAIL:-@@@}/<email>/g" | head -40 | tee /work/logs/licencia-resumen.txt

unity-editor -batchmode -nographics -projectPath /work/UnityProject -buildTarget Android \
  -accept-apiupdate -executeMethod BuildAndroid.Build -logFile /work/logs/unity-build.log
echo "código de salida de Unity: $?" | tee /work/logs/unity-salida.txt
