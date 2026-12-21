# Leap of Fate — Unofficial Android Port (Copyright-Free Launcher)

**[Español](#español)** · **[English](#english)**

---

<a name="español"></a>
## Español

Port no oficial de **Leap of Fate** (*Clever-Plays*) para dispositivos y consolas Android (**`arm64-v8a`**, Unity `2021.3.45f1`, IL2CPP Master, OpenGL ES 3 Multithreaded).

> **Aviso legal:** **Este repositorio y la APK launcher NO contienen ningún archivo con copyright del juego** (sin texturas, sprites, fuentes, bancos de sonido FMOD, música ni cinemáticas originales). Para jugar necesitas tu propia copia legal de **Leap of Fate** en **Steam (Windows)**.
>
> Juego original: **Clever-Plays**. Port Android: **Juanmote**. Proyecto comunitario no afiliado a los autores originales.

---

### Características del port Android (`v1.0.0`)

- **Paridad gráfica 1:1 con PC (Steam)**:
  - Reconstrucción 1:1 en OpenGL ES 3 de los 155 shaders del juego (`Clever-Plays/Toon/*`, `Optimised/*`, `Reflection - CubeMap`, `Toony Gooch Pro/*`, `Particles/Multiply`, `Outline`, `Hidden/Tonemapper`, `Hidden/SeparableBlur`, `Hidden/ContrastComposite`, `Hidden/BlendForBloom` con recorte HDR `[0,1]` idéntico al `NoiseAndGrain` de PC, `Hidden/LensFlareCreate`, etc.).
  - Iluminación realtime 1:1 PC, normal maps corregidos (`sRGB=0`), sombras limpias (`shadowCascades=0`), atlas PMA sin bordes rojos, barra dorada del jefe sin parpadeo y cartas de todos los niveles reparadas.
  - Soporte para cualquier relación de aspecto (`16:9`, `20:9`, `4:3`, `8:7`, `3:2`, `1:1`) con `resizeableActivity="true"` y `sensorLandscape`.
- **Audio FMOD Studio y cinemáticas**:
  - Motor de audio nativo **FMOD Studio (`arm64-v8a`)** cargando los bancos originales del usuario (`Master Bank.bank` y `Master Bank.strings.bank`).
  - Reproductor nativo **Unity `VideoPlayer`** (`.mp4` H.264) en sustitución de `AVProWindowsMedia`, con watchdog anti-bloqueos y salto limpio automático si decides no copiar cinemáticas.
- **Mandos físicos y gamepad táctil**:
  - Soporte nativo de mandos Android (AYN Odin, Retroid Pocket, Xbox, DualSense, 8BitDo, etc.) vía Rewired con botón físico `Select` para dificultad, glifos Xbox/PlayStation correctos y vibración háptica en hilo dedicado (60 FPS estables incluso en dash/teletransporte).
  - **Gamepad táctil integrado (`LoFTouchGamepad`)** con modos *Automático*, *Siempre* y *Desactivado* (protección anti-bloqueo: no permite desactivarlo si no hay mando físico conectado).
- **Sección `OPCIONES PORT` y `TRUCOS` integrados en el menú nativo**:
  - **6 Filtros de imagen** (*Ninguno, Nítido, Suave, Scanlines, CRT, CRT curvo*), **6 Perfiles de color** y control de **Brillo (`60%–120%`)**.
  - **Luz suave (`NO / SÍ`)**: opción para mantener las salas de combate (niveles 1–5) con la iluminación atenuada de sala superada (desactivada por defecto, cambio en tiempo real).
  - **Vibración** configurable, **Exportar / Importar partida** y menú de **Trucos** (*Recursos infinitos*, *Desbloquear todo* con copia de seguridad y reversión).
- **Optimización release**:
  - Compilado con **IL2CPP Master (`-O3/LTO`)** + **Multithreaded Rendering (GLES3)**, caché de mandos sin allocs GC y control de RAM en sesiones largas.

---

### Cómo instalar y jugar (Launcher + tu copia de Steam)

#### Paso 1 — Obtener la carpeta `LoF_Data` de tu copia legal de Steam (PC)
1. En **Steam** (Windows): clic derecho en **Leap of Fate** → *Administrar* → *Ver archivos locales*.
2. Verás la carpeta **`LoF_Data`**.

#### Paso 2 — (Opcional pero recomendado) Convertir las 26 cinemáticas `.avi` a `.mp4`
Los vídeos originales de PC están en formato `XviD AVI` (`666 MB`), que Android no reproduce de forma nativa. Si quieres ver todas las cinemáticas (intro, historias y finales de los 4 personajes):
- **En Windows:** instala `ffmpeg` (`winget install Gyan.FFmpeg`) y arrastra tu carpeta **`LoF_Data`** sobre [`tools/convert_videos.bat`](tools/convert_videos.bat).
- **En Linux / macOS:** ejecuta:
  ```bash
  ./tools/convert_videos.sh /ruta/a/LoF_Data
  ```
Esto genera los 26 archivos `.mp4` dentro de `LoF_Data/StreamingAssets/Windows/` ocupando solo **~179 MB** (un 73 % menos; **no necesitas copiar los `.avi`** al dispositivo Android).

> **¿Y si no conviertes los vídeos?** El juego funciona al 100 % igualmente: el launcher terminará la instalación sin errores y el juego saltará automáticamente las cinemáticas sin colgarse. Además, podrás añadir los `.mp4` más adelante copiándolos en `Android/data/com.juanmote.leapoffate/files/videos/`.

#### Paso 3 — Copiar los archivos a tu dispositivo Android
Copia la carpeta **`LoF_Data`** (sin los `.avi` si ya convertiste a `.mp4`, o solo los **14 archivos obligatorios** de la tabla de abajo manteniendo su estructura) a tu dispositivo Android — puede estar en la **memoria interna** o en una **tarjeta SD externa**.

#### Paso 4 — Instalar y ejecutar el Launcher (solo la primera vez)
1. Descarga e instala **`LeapOfFate-v1.0.0-launcher.apk`** desde la sección **Releases** de este repositorio (183 MB, requiere Android 7.0+ / API 24, `arm64-v8a`).
2. Abre **Leap of Fate**. La primera vez aparecerá la pantalla de configuración inicial.
3. Pulsa **«Seleccionar carpeta del juego»** y elige tu carpeta **`LoF_Data`** (o la carpeta padre que la contiene, tanto en almacenamiento interno como en tarjeta SD).
4. El launcher verificará los CRC32, generará el archivo OBB local en `Android/obb/com.juanmote.leapoffate/`, copiará los bancos FMOD a `Android/data/com.juanmote.leapoffate/files/fmod/` y (si existen) las cinemáticas `.mp4` a `.../files/videos/`.
5. ¡Listo! A partir de ese momento el juego arranca directamente y puedes borrar la copia temporal de `LoF_Data` para liberar espacio.

> **Espacio libre recomendado durante la primera configuración:** ~3,6 GB libres en almacenamiento interno (la OBB descomprimida ocupa ~3,1 GB + ~205 MB de bancos FMOD + ~179 MB de vídeos `.mp4`).

---

### Archivos exactos necesarios de Steam (`LoF_Data`)

Si prefieres no copiar toda la carpeta `LoF_Data`, estos son los **14 archivos obligatorios** (más `globalgamemanagers` como marcador si seleccionas `LoF_Data` directamente) para la variante **`steam-win` (Steam Windows)**:

#### 1. Raíz de `LoF_Data/` (12 archivos + marcador)
| Archivo | Tamaño exacto (bytes) | Notas |
|---|---:|---|
| `LoF_Data/globalgamemanagers` | *(marcador)* | Reconoce la carpeta si la eliges directamente |
| `LoF_Data/resources.assets` | 323 429 728 | Texturas y fuentes embebidas |
| `LoF_Data/resources.assets.resS` | 671 039 372 | Texturas principales |
| `LoF_Data/resources.resource` | 299 264 | Audio embebido |
| `LoF_Data/sharedassets0.assets` | 176 020 | Fuentes y texturas (escena 0) |
| `LoF_Data/sharedassets0.assets.resS` | 19 899 392 | Texturas compartidas (escena 0) |
| `LoF_Data/sharedassets1.assets` | 20 530 328 | Texturas embebidas (escena 1) |
| `LoF_Data/sharedassets1.assets.resS` | 38 266 844 | Texturas compartidas (escena 1) |
| `LoF_Data/sharedassets2.assets.resS` | 4 556 144 | Texturas compartidas (escena 2) |
| `LoF_Data/sharedassets3.assets.resS` | 19 869 288 | Texturas compartidas (escena 3) |
| `LoF_Data/sharedassets3.resource` | 1 067 904 | Audio (escena 3) |
| `LoF_Data/sharedassets4.assets.resS` | 6 509 976 | Texturas compartidas (escena 4) |
| `LoF_Data/sharedassets6.assets.resS` | 2 097 296 | Texturas compartidas (escena 6) |

#### 2. Audio FMOD en `LoF_Data/StreamingAssets/` (2 archivos obligatorios)
| Archivo | Tamaño exacto (bytes) | CRC32 |
|---|---:|---|
| `LoF_Data/StreamingAssets/Master Bank.bank` | 214 604 608 | `e1f78447` |
| `LoF_Data/StreamingAssets/Master Bank.strings.bank` | 53 842 | `59f5a8ae` |

#### 3. Cinemáticas en `LoF_Data/StreamingAssets/Windows/` (26 archivos `.mp4`, opcionales)
Generados con `tools/convert_videos.bat` o `tools/convert_videos.sh` a partir de los 26 `.avi` originales (`Intro_LoF.mp4`, `Logo_CP_HD.mp4`, `Aeon_*.mp4`, `Big_Mo_*.mp4`, `Mukai_*.mp4`, `Rasimov_*.mp4`).

> **Nota:** No necesitas copiar `Managed/`, `Mono/`, `Plugins/` ni los `.avi` originales si ya los convertiste a `.mp4`.

---

<a name="english"></a>
## English

Unofficial Android port of **Leap of Fate** (*Clever-Plays*) for Android handhelds, tablets, and phones (**`arm64-v8a`**, Unity `2021.3.45f1`, IL2CPP Master, OpenGL ES 3 Multithreaded).

> **Legal notice:** **This repository and the launcher APK contain ZERO copyrighted game files** (no original textures, sprites, fonts, FMOD audio banks, music, or cutscenes). You must own a legal **Steam (Windows)** copy of **Leap of Fate** to play.
>
> Original game: **Clever-Plays**. Android port: **Juanmote**. Community project, not affiliated with the original developers.

---

### Android Port Features (`v1.0.0`)

- **1:1 Visual Parity with PC (Steam)**:
  - All 155 game shaders rebuilt 1:1 for OpenGL ES 3 (`Clever-Plays/Toon/*`, `Optimised/*`, `Reflection - CubeMap`, `Toony Gooch Pro/*`, `Particles/Multiply`, `Outline`, `Hidden/Tonemapper`, `Hidden/SeparableBlur`, `Hidden/ContrastComposite`, `Hidden/BlendForBloom` replicating PC `NoiseAndGrain`'s `[0,1]` HDR clamp, `Hidden/LensFlareCreate`, etc.).
  - Real-time PC lighting, fixed normal maps (`sRGB=0`), clean shadows (`shadowCascades=0`), red-bleed-free PMA atlases, flicker-free boss bar, and fixed deck/card textures across all levels.
  - Universal aspect ratio support (`16:9`, `20:9`, `4:3`, `8:7`, `3:2`, `1:1`) via `resizeableActivity="true"` and `sensorLandscape`.
- **FMOD Studio Audio & Cutscenes**:
  - Native **`arm64-v8a` FMOD Studio** runtime loading the user's original `Master Bank.bank` and `Master Bank.strings.bank`.
  - Native **Unity `VideoPlayer`** (`.mp4` H.264) replacing `AVProWindowsMedia`, with stall watchdog and graceful auto-skip if cutscenes are omitted.
- **Physical Gamepads & Touch Controls**:
  - Native Android controller support (AYN Odin, Retroid Pocket, Xbox, DualSense, 8BitDo, etc.) via Rewired with physical `Select` difficulty toggle, accurate Xbox/PlayStation button prompts, and dedicated-thread haptics (locked 60 FPS during dash/teleport).
  - **Built-in Touch Gamepad (`LoFTouchGamepad`)** with *Auto*, *Always*, and *Disabled* modes (anti-lockout safeguard prevents disabling touch controls when no physical controller is connected).
- **Native `PORT OPTIONS` & `CHEATS` Menus**:
  - **6 Image Filters** (*None, Sharp, Soft, Scanlines, CRT, Curved CRT*), **6 Color Profiles**, and **Brightness (`60%–120%`)**.
  - **Soft Light (`OFF / ON`)**: optional toggle to keep combat rooms (levels 1–5) at the dimmed post-combat lighting intensity (off by default, live toggle).
  - Configurable **Vibration**, **Export / Import Save**, and **Cheats** (*Infinite Resources*, *Unlock All* with backup & revert).
- **Release Optimization**:
  - Built with **IL2CPP Master (`-O3/LTO`)** + **Multithreaded Rendering (GLES3)**, zero-alloc PostFX runner, cached gamepad polling, and capped log memory for long play sessions.

---

### How to Install & Play (Launcher + Your Steam Copy)

#### Step 1 — Locate `LoF_Data` from your legal Steam (Windows) copy
1. In **Steam** (PC): right-click **Leap of Fate** → *Manage* → *Browse local files*.
2. Locate the **`LoF_Data`** folder.

#### Step 2 — (Optional, Recommended) Convert the 26 `.avi` cutscenes to `.mp4`
The original PC cutscenes are `XviD AVI` (`666 MB`), which Android cannot decode natively. To play all cutscenes (intro, character backstories, and endings):
- **Windows:** install `ffmpeg` (`winget install Gyan.FFmpeg`) and drag-and-drop your **`LoF_Data`** folder onto [`tools/convert_videos.bat`](tools/convert_videos.bat).
- **Linux / macOS:** run:
  ```bash
  ./tools/convert_videos.sh /path/to/LoF_Data
  ```
This creates 26 Android-ready `.mp4` files inside `LoF_Data/StreamingAssets/Windows/` taking only **~179 MB** (73% smaller — **you do not need to copy the `.avi` files** to Android).

> **Skipping video conversion?** The game still works 100%: setup finishes without errors and missing cutscenes are cleanly skipped without freezing. You can add the converted `.mp4` files at any time later by placing them in `Android/data/com.juanmote.leapoffate/files/videos/`.

#### Step 3 — Copy the files to your Android device
Copy the **`LoF_Data`** folder (without `.avi` files if converted, or only the **14 required files** listed below keeping the exact folder structure) to your Android device — either **internal storage** or an **external SD card**.

#### Step 4 — Install and run the Launcher (first time only)
1. Download and install **`LeapOfFate-v1.0.0-launcher.apk`** from the **Releases** section of this repository (183 MB, requires Android 7.0+ / API 24, `arm64-v8a`).
2. Launch **Leap of Fate**. On first start, the setup screen will appear.
3. Tap **“Select game folder”** and pick your **`LoF_Data`** folder (or its parent folder, on internal storage or SD card).
4. The launcher verifies CRC32 checksums, builds the local OBB in `Android/obb/com.juanmote.leapoffate/`, copies FMOD banks to `Android/data/com.juanmote.leapoffate/files/fmod/`, and (if present) copies `.mp4` cutscenes to `.../files/videos/`.
5. Done! Future launches boot straight into the game, and you may delete the temporary `LoF_Data` copy to reclaim space.

> **Recommended free space during first-time setup:** ~3.6 GB free on internal storage (~3.1 GB uncompressed OBB + ~205 MB FMOD banks + ~179 MB `.mp4` cutscenes).

---

### Exact Required Files from Steam (`LoF_Data`)

If you prefer copying only the minimum files instead of the entire `LoF_Data` folder, here are the **14 required files** (plus `globalgamemanagers` as a folder marker if picking `LoF_Data` directly) for **`steam-win` (Steam Windows)**:

#### 1. Root of `LoF_Data/` (12 files + marker)
| File | Exact Size (bytes) | Notes |
|---|---:|---|
| `LoF_Data/globalgamemanagers` | *(marker)* | Used to detect `LoF_Data` if selected directly |
| `LoF_Data/resources.assets` | 323,429,728 | Embedded textures & fonts |
| `LoF_Data/resources.assets.resS` | 671,039,372 | Main game textures |
| `LoF_Data/resources.resource` | 299,264 | Embedded audio |
| `LoF_Data/sharedassets0.assets` | 176,020 | Scene 0 fonts & textures |
| `LoF_Data/sharedassets0.assets.resS` | 19,899,392 | Scene 0 shared textures |
| `LoF_Data/sharedassets1.assets` | 20,530,328 | Scene 1 embedded textures |
| `LoF_Data/sharedassets1.assets.resS` | 38,266,844 | Scene 1 shared textures |
| `LoF_Data/sharedassets2.assets.resS` | 4,556,144 | Scene 2 shared textures |
| `LoF_Data/sharedassets3.assets.resS` | 19,869,288 | Scene 3 shared textures |
| `LoF_Data/sharedassets3.resource` | 1,067,904 | Scene 3 audio |
| `LoF_Data/sharedassets4.assets.resS` | 6,509,976 | Scene 4 shared textures |
| `LoF_Data/sharedassets6.assets.resS` | 2,097,296 | Scene 6 shared textures |

#### 2. FMOD Audio in `LoF_Data/StreamingAssets/` (2 required files)
| File | Exact Size (bytes) | CRC32 |
|---|---:|---|
| `LoF_Data/StreamingAssets/Master Bank.bank` | 214,604,608 | `e1f78447` |
| `LoF_Data/StreamingAssets/Master Bank.strings.bank` | 53,842 | `59f5a8ae` |

#### 3. Cutscenes in `LoF_Data/StreamingAssets/Windows/` (26 optional `.mp4` files)
Generated with `tools/convert_videos.bat` or `tools/convert_videos.sh` from the original 26 `.avi` files (`Intro_LoF.mp4`, `Logo_CP_HD.mp4`, `Aeon_*.mp4`, `Big_Mo_*.mp4`, `Mukai_*.mp4`, `Rasimov_*.mp4`).

---

## Technical Architecture & Building from Scratch / Arquitectura técnica y compilación

1. **Extract your legal PC copy (`LoF_Data`)** with **AssetRipper 2.0.0** into `/tmp/lof_work/UnityProject`.
2. **Build Split Binary (`LOF_GENERIC=1`)** using Docker (`unityci/editor:ubuntu-2021.3.45f1-android-3`):
   ```bash
   LOF_GENERIC=1 APK_VERSION=100 APK_VERSION_NAME=1.0.0 \
     UNITY_EMAIL=... UNITY_PASSWORD=... MOD_KEYSTORE_B64=... MOD_KEYSTORE_PASSWORD=... \
     bash tools/local-build.sh
   ```
   - `BuildAndroid.cs` applies PC texture formats (`tools/generica/texformats.tsv`, 808/808 textures matched), prepends the empty `LoFBoot.unity` scene (`0`), and exports Split Binary (`LeapOfFate.apk` 29 MB + `LeapOfFate.main.obb`).
3. **Strip all copyrighted assets into mold + manifest (`tools/generica/make_generic.py`)**:
   ```bash
   python3 tools/generica/make_generic.py \
     /tmp/lof_work/build/LeapOfFate.apk \
     /tmp/lof_work/build/LeapOfFate.main.obb \
     /tmp/lof_work/build/LeapOfFate-v1.0.0-launcher-unsigned.apk \
     steam-win=/path/to/LoF_Data
   ```
   - Zeroes out 804 game textures (`DXT1/DXT5` + identical), 5/5 AudioClips, and 10/10 Fonts, excludes all FMOD `.bank` and video files, and records exact CRC32s for all 9,115 OBB entries + 2 FMOD banks in `assets/lof/manifest-steam-win.txt`.
4. **Verify under strict 64 MB heap (`tools/generica/ObbTest.java`)**:
   ```bash
   javac -d /tmp/obbtest tools/generica/LoFObbBuilder.java tools/generica/ObbTest.java
   java -Xmx64m -cp /tmp/obbtest ObbTest LeapOfFate-v1.0.0-launcher-unsigned.apk steam-win /path/to/LoF_Data /tmp/test.obb
   ```
5. **Align & sign (v1 + v2 + v3)**:
   ```bash
   zipalign -f -p 4 LeapOfFate-v1.0.0-launcher-unsigned.apk LeapOfFate-v1.0.0-launcher-aligned.apk
   apksigner sign --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
     --ks /tmp/mod.keystore --ks-key-alias mod --out LeapOfFate-v1.0.0-launcher.apk LeapOfFate-v1.0.0-launcher-aligned.apk
   apksigner verify --verbose --min-sdk-version 24 LeapOfFate-v1.0.0-launcher.apk
   ```

Full technical development log: [PROJECT_STATUS.md](PROJECT_STATUS.md).
