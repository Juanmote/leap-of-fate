#!/bin/bash
# Parches 100% idempotentes para compilar Leap of Fate en Unity 2021.3.45f1 (Android arm64 IL2CPP OpenGL ES 3).
# Uso: parches.sh <UnityProject> [logs_dir]
set -euo pipefail

PROJ="${1:?Falta ruta a UnityProject}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ASSETS="$PROJ/Assets"

echo "[LOF-PARCHES] Aplicando parches idempotentes en $PROJ"

# 1. Eliminar DLLs de sistema duplicadas que AssetRipper exporta y chocan con .NET 4.x en Unity 2021
rm -f "$ASSETS/Plugins/System.Runtime.CompilerServices.Unsafe.dll" \
      "$ASSETS/Plugins/System.Runtime.CompilerServices.Unsafe.dll.meta" \
      "$ASSETS/Plugins/System.Runtime.InteropServices.dll" \
      "$ASSETS/Plugins/System.Runtime.InteropServices.dll.meta"

# Eliminar demos de Rewired no usadas que referencian APIs eliminadas (GUITexture/GUIText)
rm -rf "$ASSETS/Scripts/Assembly-CSharp/Rewired/Demos" \
       "$ASSETS/Scripts/Assembly-CSharp/Rewired/Demos.meta"

# Eliminar AssemblyInfo.cs duplicado de Assembly-UnityScript (choca con Assembly-CSharp/Properties/AssemblyInfo.cs)
rm -f "$ASSETS/Scripts/Assembly-UnityScript/Properties/AssemblyInfo.cs" \
      "$ASSETS/Scripts/Assembly-UnityScript/Properties/AssemblyInfo.cs.meta"

# 2. Instalar librerías nativas FMOD Studio 1.10.20 (arm64-v8a) + fmod.jar
mkdir -p "$ASSETS/Plugins/Android/libs/arm64-v8a"
cp -f "$REPO_DIR/tools/fmod_android/fmod.jar" "$ASSETS/Plugins/Android/fmod.jar"
cp -f "$REPO_DIR/tools/fmod_android/libs/arm64-v8a/libfmod.so" "$ASSETS/Plugins/Android/libs/arm64-v8a/libfmod.so"
cp -f "$REPO_DIR/tools/fmod_android/libs/arm64-v8a/libfmodstudio.so" "$ASSETS/Plugins/Android/libs/arm64-v8a/libfmodstudio.so"

# 3. Stubs de APIs eliminadas en Unity 2021 (GUIText, GUITexture, ParticleEmitter, Particle)
mkdir -p "$ASSETS/Scripts/PortAndroid"
cat <<'EOF' > "$ASSETS/Scripts/PortAndroid/Unity5LegacyStubs.cs"
// Stubs mínimos para que scripts legacy de Unity 5.3 (iTween, ObjectLabel, LightningBolt) compilen en Unity 2021.
#if UNITY_2019_3_OR_NEWER
namespace UnityEngine
{
    public class GUIText : Component
    {
        public Material material;
        public string text;
        public Color color;
    }

    public class GUITexture : Component
    {
        public Color color;
        public Texture texture;
        public Rect pixelInset;
    }

    public struct Particle
    {
        public Vector3 position;
        public Vector3 velocity;
        public float size;
        public float energy;
        public float startEnergy;
        public Color color;
    }

    public class ParticleEmitter : Component
    {
        public bool emit;
        public Particle[] particles = new Particle[0];
        public int particleCount { get { return particles != null ? particles.Length : 0; } }
        public void Emit(int count) { particles = new Particle[count]; }
        public void ClearParticles() { particles = new Particle[0]; }
    }
}
#endif
EOF

# 4. Parches C# en Python (FMOD 1.10.20, SteamManager, VideoPlayer nativo MP4, LightningBolt null-check)
python3 - "$ASSETS" <<'PYEOF'
import os, sys, re

assets = sys.argv[1]

def write_if_changed(path, content):
    if os.path.exists(path):
        old = open(path, "r", encoding="utf-8", errors="ignore").read()
        if old == content:
            return
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    print(f"  [PATCH] {os.path.relpath(path, assets)}")

# 4a. FMOD/VERSION.cs -> 1.10.20 (69664) + dll "fmod" en Android
ver_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD/VERSION.cs")
if os.path.exists(ver_cs):
    write_if_changed(ver_cs, """namespace FMOD
{
\tpublic class VERSION
\t{
\t\t// Port Android: librerías nativas FMOD 1.10.20 (0x00011020) retrocompatibles con bancos v68
\t\tpublic const int number = 69664;
#if UNITY_ANDROID && !UNITY_EDITOR
\t\tpublic const string dll = "fmod";
#else
\t\tpublic const string dll = "fmodstudio";
#endif
\t}
}
""")

# 4b. FMOD/Studio/VCA.cs -> FMOD_Studio_VCA_GetVolume / SetVolume (1.10.20)
vca_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD/Studio/VCA.cs")
if os.path.exists(vca_cs):
    txt = open(vca_cs, "r", encoding="utf-8", errors="ignore").read()
    if "FMOD_Studio_VCA_GetFaderLevel" in txt:
        txt = txt.replace(
            "return FMOD_Studio_VCA_GetFaderLevel(rawPtr, out volume);",
            "float finalVol; return FMOD_Studio_VCA_GetVolume(rawPtr, out volume, out finalVol);"
        )
        txt = txt.replace(
            "return FMOD_Studio_VCA_SetFaderLevel(rawPtr, volume);",
            "return FMOD_Studio_VCA_SetVolume(rawPtr, volume);"
        )
        txt = txt.replace(
            "private static extern RESULT FMOD_Studio_VCA_GetFaderLevel(IntPtr vca, out float value);",
            "private static extern RESULT FMOD_Studio_VCA_GetVolume(IntPtr vca, out float volume, out float finalvolume);"
        )
        txt = txt.replace(
            "private static extern RESULT FMOD_Studio_VCA_SetFaderLevel(IntPtr vca, float value);",
            "private static extern RESULT FMOD_Studio_VCA_SetVolume(IntPtr vca, float value);"
        )
        write_if_changed(vca_cs, txt)

# 4c. FMOD/Studio/Bus.cs -> FMOD_Studio_Bus_GetVolume / SetVolume (1.10.20)
bus_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD/Studio/Bus.cs")
if os.path.exists(bus_cs):
    txt = open(bus_cs, "r", encoding="utf-8", errors="ignore").read()
    if "FMOD_Studio_Bus_GetFaderLevel" in txt:
        txt = txt.replace(
            "return FMOD_Studio_Bus_GetFaderLevel(rawPtr, out volume);",
            "float finalVol; return FMOD_Studio_Bus_GetVolume(rawPtr, out volume, out finalVol);"
        )
        txt = txt.replace(
            "return FMOD_Studio_Bus_SetFaderLevel(rawPtr, volume);",
            "return FMOD_Studio_Bus_SetVolume(rawPtr, volume);"
        )
        txt = txt.replace(
            "private static extern RESULT FMOD_Studio_Bus_GetFaderLevel(IntPtr bus, out float value);",
            "private static extern RESULT FMOD_Studio_Bus_GetVolume(IntPtr bus, out float volume, out float finalvolume);"
        )
        txt = txt.replace(
            "private static extern RESULT FMOD_Studio_Bus_SetFaderLevel(IntPtr bus, float value);",
            "private static extern RESULT FMOD_Studio_Bus_SetVolume(IntPtr bus, float value);"
        )
        write_if_changed(bus_cs, txt)

# 4d. FMOD_Listener.cs -> en Android cargar bancos desde persistentDataPath/fmod (launcher) o android_asset (APK completa)
fl_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD_Listener.cs")
if os.path.exists(fl_cs):
    txt = open(fl_cs, "r", encoding="utf-8", errors="ignore").read()
    orig_fl = txt
    if "LOF_ANDROID_FMOD_BANKS" not in txt:
        old = 'string[] array = File.ReadAllLines(streamingAsset);'
        new = '/* LOF_ANDROID_FMOD_BANKS */ string[] array = (Application.platform == RuntimePlatform.Android) ? new string[] { "Master Bank.strings.bank", "Master Bank.bank" } : File.ReadAllLines(streamingAsset);'
        if old in txt:
            txt = txt.replace(old, new)
    if "LOF_ANDROID_FMOD_EXT_DIR" not in txt:
        old_gs = 'empty = (Application.platform == RuntimePlatform.Android) ? "file:///android_asset" : Application.streamingAssetsPath;\n\t\treturn empty + "/" + fileName;'
        new_gs = '/* LOF_ANDROID_FMOD_EXT_DIR */\n\t\tif (Application.platform == RuntimePlatform.Android)\n\t\t{\n\t\t\tstring extBank = Path.Combine(Path.Combine(Application.persistentDataPath, "fmod"), fileName);\n\t\t\tif (File.Exists(extBank)) return extBank;\n\t\t\treturn "file:///android_asset/" + fileName;\n\t\t}\n\t\treturn Application.streamingAssetsPath + "/" + fileName;'
        if old_gs in txt:
            txt = txt.replace(old_gs, new_gs)
    if txt != orig_fl:
        write_if_changed(fl_cs, txt)

# 4e. SteamManager.cs -> desactivar Steam en Android sin cerrar la app
sm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/SteamManager.cs")
if os.path.exists(sm_cs):
    txt = open(sm_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_NO_STEAM" not in txt:
        old = "if (Application.isEditor)\n\t\t{\n\t\t\treturn;\n\t\t}"
        new = "if (Application.isEditor || Application.platform == RuntimePlatform.Android) /* LOF_ANDROID_NO_STEAM */\n\t\t{\n\t\t\tm_bInitialized = false;\n\t\t\treturn;\n\t\t}"
        if old in txt:
            txt = txt.replace(old, new)
            write_if_changed(sm_cs, txt)

# 4f. scr_VideoPlayerWindows.cs -> reemplazar AVProWindowsMedia por UnityEngine.Video.VideoPlayer nativo (.mp4)
vp_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_VideoPlayerWindows.cs")
if os.path.exists(vp_cs):
    write_if_changed(vp_cs, """// LOF_ANDROID_VIDEO_PLAYER_V2: Reemplazo nativo de AVProWindowsMedia por UnityEngine.Video.VideoPlayer (.mp4)
using System;
using System.Collections.Generic;
using System.IO;
using UnityEngine;
using UnityEngine.Video;

public class scr_VideoPlayerWindows : MonoBehaviour
{
\tpublic List<string> videos;
\tpublic AVProWindowsMediaMovie.ColourFormat colourFormat = AVProWindowsMediaMovie.ColourFormat.YCbCr_HD;
\tpublic bool useDisplaySync;
\tpublic bool ignoreFlips = true;
\tpublic FilterMode textureFilterMode = FilterMode.Bilinear;
\tpublic TextureWrapMode textureWrapMode = TextureWrapMode.Clamp;

\tprivate VideoPlayer _vp;
\tprivate RenderTexture _rt;
\tprivate bool _wantPlay;
\tprivate bool _started;
\tprivate bool _finished;
\tprivate bool _failed;
\tprivate bool _pendingComplete;
\tprivate float _prepareStartTime;
\tprivate long _lastFrame = -1;
\tprivate float _lastFrameTime;

\tpublic Action OnPlaybackCompleted = () => {};

\tpublic Texture OutputTexture
\t{
\t\tget { return _rt; }
\t}

\tpublic AVProWindowsMedia MovieInstance
\t{
\t\tget { return null; }
\t}

\tprivate void EnsurePlayer()
\t{
\t\tif (_vp == null)
\t\t{
\t\t\t_vp = GetComponent<VideoPlayer>();
\t\t\tif (_vp == null) _vp = gameObject.AddComponent<VideoPlayer>();
\t\t\t_vp.playOnAwake = false;
\t\t\t_vp.isLooping = false;
\t\t\t_vp.renderMode = VideoRenderMode.RenderTexture;
\t\t\t_vp.audioOutputMode = VideoAudioOutputMode.Direct;
\t\t\t_vp.source = VideoSource.Url;
\t\t\t_vp.prepareCompleted += HandlePrepared;
\t\t\t_vp.loopPointReached += HandleLoopPointReached;
\t\t\t_vp.errorReceived += HandleError;
\t\t}
\t\tif (_rt == null)
\t\t{
\t\t\t_rt = new RenderTexture(1280, 720, 0, RenderTextureFormat.ARGB32);
\t\t\t_rt.Create();
\t\t\t_vp.targetTexture = _rt;
\t\t}
\t}

\tprivate void HandlePrepared(VideoPlayer source)
\t{
\t\tif (_wantPlay && !_finished)
\t\t{
\t\t\t_started = true;
\t\t\t_lastFrame = -1;
\t\t\t_lastFrameTime = Time.realtimeSinceStartup;
\t\t\tsource.Play();
\t\t}
\t}

\tprivate void HandleLoopPointReached(VideoPlayer source)
\t{
\t\tif (!_finished)
\t\t{
\t\t\t_finished = true;
\t\t\tOnPlaybackCompleted();
\t\t}
\t}

\tprivate void HandleError(VideoPlayer source, string message)
\t{
\t\tDebug.LogError("[LOF-Video] Error: " + message);
\t\t_failed = true;
\t\t// Diferir OnPlaybackCompleted al siguiente Update() tras Play() para asegurar que VideoEnded ya está suscrito
\t\tif (_wantPlay && !_finished)
\t\t{
\t\t\t_pendingComplete = true;
\t\t}
\t}

\tpublic bool LoadMovie(int idx)
\t{
\t\tif (videos == null || idx >= videos.Count || idx < 0 || string.IsNullOrEmpty(videos[idx]))
\t\t{
\t\t\tDebug.LogError("[LOF-Video] No Video at index " + idx);
\t\t\treturn false;
\t\t}
\t\treturn LoadMovie(videos[idx]);
\t}

\tpublic bool LoadMovie(string videoName)
\t{
\t\tif (string.IsNullOrEmpty(videoName)) return false;
\t\tEnsurePlayer();
\t\t_wantPlay = false;
\t\t_started = false;
\t\t_finished = false;
\t\t_failed = false;
\t\t_pendingComplete = false;
\t\t_lastFrame = -1;
\t\t_prepareStartTime = Time.realtimeSinceStartup;
\t\t_lastFrameTime = _prepareStartTime;
\t\tstring filePath = GetFilePath(videoName);
\t\t_vp.url = filePath;
\t\t_vp.Prepare();
\t\treturn true;
\t}

\tpublic void Update()
\t{
\t\tif (_finished) return;
\t\tif (_pendingComplete)
\t\t{
\t\t\t_pendingComplete = false;
\t\t\t_finished = true;
\t\t\tOnPlaybackCompleted();
\t\t\treturn;
\t\t}
\t\tif (_vp == null) return;
\t\tfloat now = Time.realtimeSinceStartup;
\t\tif (_wantPlay && !_started && _vp.isPrepared)
\t\t{
\t\t\t_started = true;
\t\t\t_lastFrame = -1;
\t\t\t_lastFrameTime = now;
\t\t\t_vp.Play();
\t\t}
\t\telse if (_wantPlay && !_started && (now - _prepareStartTime) > 10f)
\t\t{
\t\t\tDebug.LogWarning("[LOF-Video] Prepare timeout (10s), skipping video: " + _vp.url);
\t\t\t_finished = true;
\t\t\tOnPlaybackCompleted();
\t\t}
\t\telse if (_started)
\t\t{
\t\t\tif (_vp.frame != _lastFrame)
\t\t\t{
\t\t\t\t_lastFrame = _vp.frame;
\t\t\t\t_lastFrameTime = now;
\t\t\t}
\t\t\telse if ((now - _lastFrameTime) > 4f)
\t\t\t{
\t\t\t\tDebug.LogWarning("[LOF-Video] Playback stalled at frame " + _vp.frame + ", completing video: " + _vp.url);
\t\t\t\t_finished = true;
\t\t\t\tOnPlaybackCompleted();
\t\t\t\treturn;
\t\t\t}
\t\t\tif (_vp.isPrepared && !_vp.isPlaying && _vp.frame > 0 && _vp.frameCount > 0 && (ulong)_vp.frame >= _vp.frameCount - 2)
\t\t\t{
\t\t\t\t_finished = true;
\t\t\t\tOnPlaybackCompleted();
\t\t\t}
\t\t}
\t}

\tpublic void Play()
\t{
\t\t_wantPlay = true;
\t\tif (_failed && !_finished)
\t\t{
\t\t\t_pendingComplete = true;
\t\t\treturn;
\t\t}
\t\tif (_vp != null && _vp.isPrepared)
\t\t{
\t\t\t_started = true;
\t\t\t_lastFrame = -1;
\t\t\t_lastFrameTime = Time.realtimeSinceStartup;
\t\t\t_vp.Play();
\t\t}
\t}

\tpublic void Pause()
\t{
\t\t_wantPlay = false;
\t\tif (_vp != null) _vp.Pause();
\t}

\tpublic void Stop()
\t{
\t\tUnloadMovie();
\t}

\tpublic string GetFilePath(string videoName)
\t{
\t\tstring mp4 = Path.ChangeExtension(videoName, ".mp4");
\t\tstring extPath = Path.Combine(Path.Combine(Application.persistentDataPath, "videos"), mp4);
\t\tif (File.Exists(extPath)) return extPath;
\t\treturn Application.streamingAssetsPath + "/Windows/" + mp4;
\t}

\tpublic void UnloadMovie()
\t{
\t\t_wantPlay = false;
\t\t_started = false;
\t\tif (_vp != null) _vp.Stop();
\t}

\tprivate void OnDestroy()
\t{
\t\tUnloadMovie();
\t\tif (_rt != null)
\t\t{
\t\t\t_rt.Release();
\t\t\tDestroy(_rt);
\t\t\t_rt = null;
\t\t}
\t}
}
""")

# 4g. scr_ActualVideoPlayerWindows.cs -> no requerir MovieInstance != null
avp_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_ActualVideoPlayerWindows.cs")
if os.path.exists(avp_cs):
    write_if_changed(avp_cs, """// LOF_ANDROID_VIDEO_PLAYER
using UnityEngine;

public class scr_ActualVideoPlayerWindows : MonoBehaviour
{
\tpublic MeshRenderer mesh;
\tpublic scr_VideoPlayerWindows videoPlayer;
\tpublic Texture2D defaultTexture;

\tprivate void Update()
\t{
\t\tbool flag = false;
\t\tif (videoPlayer != null)
\t\t{
\t\t\tTexture outputTexture = videoPlayer.OutputTexture;
\t\t\tif (outputTexture != null)
\t\t\t{
\t\t\t\tApplyMapping(outputTexture, false);
\t\t\t\tflag = true;
\t\t\t}
\t\t}
\t\tif (!flag) ApplyMapping(defaultTexture, false);
\t}

\tprivate void ApplyMapping(Texture texture, bool requiresYFlip)
\t{
\t\tif (mesh != null && texture != null)
\t\t{
\t\t\tVector2 mainTextureScale = requiresYFlip ? new Vector2(1f, -1f) : Vector2.one;
\t\t\tVector2 mainTextureOffset = requiresYFlip ? new Vector2(0f, 1f) : Vector2.zero;
\t\t\tMaterial[] materials = mesh.materials;
\t\t\tforeach (Material material in materials)
\t\t\t{
\t\t\t\tmaterial.mainTexture = texture;
\t\t\t\tmaterial.mainTextureScale = mainTextureScale;
\t\t\t\tmaterial.mainTextureOffset = mainTextureOffset;
\t\t\t}
\t\t}
\t}

\tprivate void OnEnable() { Update(); }
\tprivate void OnDisable() { ApplyMapping(defaultTexture, false); }
}
""")

# 4h. LightningBolt.cs -> evitar NullReferenceException si no hay ParticleEmitter en Unity 2021
lb_cs = os.path.join(assets, "Scripts/Assembly-CSharp/LightningBolt.cs")
if os.path.exists(lb_cs):
    txt = open(lb_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_LB_GUARD" not in txt:
        txt = txt.replace(
            "GetComponent<ParticleEmitter>().emit = false;",
            "/* LOF_ANDROID_LB_GUARD */ if (GetComponent<ParticleEmitter>() == null) { enabled = false; return; }\n\t\tGetComponent<ParticleEmitter>().emit = false;"
        )
        write_if_changed(lb_cs, txt)

# 4i. Eliminar enums RuntimePlatform obsoletos en Unity 2021 (OSXDashboardPlayer, WP8Player, BlackBerryPlayer, MetroPlayer*)
for rel in (
    "Plugins/Assembly-CSharp-firstpass/FMOD_Listener.cs",
    "Scripts/Assembly-CSharp/UICamera.cs",
    "Scripts/Assembly-CSharp/scr_ExitButton.cs",
    "Scripts/Assembly-CSharp/UIInput.cs",
):
    p = os.path.join(assets, rel)
    if not os.path.exists(p):
        continue
    t = open(p, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = t.replace(" || Application.platform == RuntimePlatform.OSXDashboardPlayer", "")
    t = t.replace(" || Application.platform == RuntimePlatform.WP8Player", "")
    t = t.replace(" || Application.platform == RuntimePlatform.BlackBerryPlayer", "")
    t = t.replace("if (Application.platform == RuntimePlatform.BlackBerryPlayer)", "if (false)")
    t = t.replace(
        'empty = ((Application.platform == RuntimePlatform.Android) ? "file:///android_asset" : ((Application.platform != RuntimePlatform.MetroPlayerARM && Application.platform != RuntimePlatform.MetroPlayerX86 && Application.platform != RuntimePlatform.MetroPlayerX64) ? Application.streamingAssetsPath : "ms-appx:///Data/StreamingAssets"));',
        'empty = (Application.platform == RuntimePlatform.Android) ? "file:///android_asset" : Application.streamingAssetsPath;'
    )
    if t != orig:
        write_if_changed(p, t)

# 4j. DepthOfField.cs -> Graphics.DrawProceduralIndirectNow en Unity 2021
dof_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/UnityStandardAssets/ImageEffects/DepthOfField.cs")
if os.path.exists(dof_cs):
    t = open(dof_cs, "r", encoding="utf-8", errors="ignore").read()
    if "Graphics.DrawProceduralIndirect(" in t:
        t = t.replace("Graphics.DrawProceduralIndirect(", "Graphics.DrawProceduralIndirectNow(")
        write_if_changed(dof_cs, t)

# 4k. scr_PlayTexture.cs -> eliminar MovieTexture obsoleto en Unity 2021
pt_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PlayTexture.cs")
if os.path.exists(pt_cs):
    write_if_changed(pt_cs, """// LOF_ANDROID_NO_MOVIETEXTURE
using UnityEngine;

public class scr_PlayTexture : MonoBehaviour
{
\tpublic bool hideAtEnd;
\tpublic AudioSource audioS;
\tpublic void PlayMovie() {}
\tpublic void StopMovie() { gameObject.SetActive(false); }
}
""")

# 4l. WebPlayer / XBOX360 / lightmapFar / Profiler en Unity 2021
for rel in (
    "Scripts/Assembly-CSharp/NGUITools.cs",
    "Scripts/Assembly-CSharp/PlayFab/PlayFabData.cs",
    "Scripts/Assembly-CSharp/UIInput.cs",
    "Scripts/Assembly-CSharp/UIPanel.cs",
    "Scripts/Assembly-CSharp/scr_RoomGenerator.cs",
    "Scripts/Assembly-CSharp/scr_CustomInfo.cs",
):
    p = os.path.join(assets, rel)
    if not os.path.exists(p):
        continue
    t = open(p, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = t.replace("Application.platform != RuntimePlatform.WindowsWebPlayer && Application.platform != RuntimePlatform.OSXWebPlayer", "true")
    t = t.replace(" | (Application.platform == RuntimePlatform.WindowsWebPlayer) | (Application.platform == RuntimePlatform.OSXWebPlayer)", "")
    t = t.replace(" && platform != RuntimePlatform.OSXWebPlayer", "")
    t = t.replace(" || Application.platform == RuntimePlatform.XBOX360", "")
    t = t.replace(" || Application.platform == RuntimePlatform.WindowsWebPlayer", "")
    t = t.replace(".lightmapFar", ".lightmapColor")
    t = t.replace(".lightmapNear", ".lightmapDir")
    if "UnityEngine.Profiling.Profiler" not in t and "Profiler.usedHeapSize" in t:
        t = t.replace("Profiler.usedHeapSize", "UnityEngine.Profiling.Profiler.usedHeapSize")
    if t != orig:
        write_if_changed(p, t)

# 4m. FMOD/Studio/System.cs -> reemplazar headerversion inlined 67330u por 69664u (1.10.20)
fsys_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD/Studio/System.cs")
if os.path.exists(fsys_cs):
    t = open(fsys_cs, "r", encoding="utf-8", errors="ignore").read()
    if "67330u" in t:
        t = t.replace("67330u", "69664u")
        write_if_changed(fsys_cs, t)

# 4n. FMOD_StudioSystem.cs -> llamar org.fmod.FMOD.init(activity) en Android y desactivar LIVEUPDATE
fss_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/FMOD_StudioSystem.cs")
if os.path.exists(fss_cs):
    t = open(fss_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_FMOD_JAVA_INIT" not in t:
        t = t.replace(
            'ERRCHECK(FMOD.Studio.System.create(out this.system));',
            '''/* LOF_ANDROID_FMOD_JAVA_INIT */
#if UNITY_ANDROID && !UNITY_EDITOR
\t\t\ttry
\t\t\t{
\t\t\t\tusing (AndroidJavaClass up = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
\t\t\t\tusing (AndroidJavaObject act = up.GetStatic<AndroidJavaObject>("currentActivity"))
\t\t\t\tusing (AndroidJavaClass fmodJava = new AndroidJavaClass("org.fmod.FMOD"))
\t\t\t\t{
\t\t\t\t\tfmodJava.CallStatic("init", act);
\t\t\t\t}
\t\t\t}
\t\t\tcatch (Exception ex) { UnityEngine.Debug.LogError("[LOF] org.fmod.FMOD.init: " + ex); }
#endif
\t\t\tERRCHECK(FMOD.Studio.System.create(out this.system));''',
            1
        )
    if "iNITFLAGS |= FMOD.Studio.INITFLAGS.LIVEUPDATE;" in t and "if (Application.platform != RuntimePlatform.Android) iNITFLAGS |= FMOD.Studio.INITFLAGS.LIVEUPDATE;" not in t:
        t = t.replace(
            "iNITFLAGS |= FMOD.Studio.INITFLAGS.LIVEUPDATE;",
            "if (Application.platform != RuntimePlatform.Android) iNITFLAGS |= FMOD.Studio.INITFLAGS.LIVEUPDATE;"
        )
    if t != orig:
        write_if_changed(fss_cs, t)

# 4o. AVProWindowsMediaManager.cs -> evitar DllNotFoundException ('AVProWindowsMedia') en Android
avm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/AVProWindowsMediaManager.cs")
if os.path.exists(avm_cs):
    t = open(avm_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_NO_AVPRO" not in t:
        t = t.replace(
            "protected bool Init()\n\t{",
            "protected bool Init()\n\t{\n\t\t/* LOF_ANDROID_NO_AVPRO */ if (Application.platform == RuntimePlatform.Android) { _isInitialised = true; return true; }"
        )
        t = t.replace(
            "public void Update()\n\t{",
            "public void Update()\n\t{\n\t\tif (Application.platform == RuntimePlatform.Android) return;"
        )
        t = t.replace(
            "public void Deinit()\n\t{",
            "public void Deinit()\n\t{\n\t\tif (Application.platform == RuntimePlatform.Android) return;"
        )
    if t != orig:
        write_if_changed(avm_cs, t)

# 4p. FMOD_Listener.cs -> log claro de carga de bancos en Android
if os.path.exists(fl_cs):
    t = open(fl_cs, "r", encoding="utf-8", errors="ignore").read()
    if "[LOF-FMOD]" not in t:
        t = t.replace(
            'UnityUtil.Log("bank load: " + ((!(bank != null)) ? "failed!!" : "suceeded"));',
            'UnityEngine.Debug.Log("[LOF-FMOD] Bank " + fileName + " -> " + rESULT + " valid=" + (bank != null));'
        )
        write_if_changed(fl_cs, t)

# 4q. scr_UserInput.cs -> modo híbrido Android (Rewired mando <-> táctil nativo iOS, sin salto a ratón PC)
ui_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_UserInput.cs")
if os.path.exists(ui_cs):
    t = open(ui_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_HYBRID_INPUT" not in t:
        # En Start(): en Android arrancar con mando si hay joystick conectado, o táctil nativo si no
        t = t.replace(
            "\t\tpcControls = true;\n\t\tif (scr_DevManager.Instance.forceTouchControl)",
            """\t\t/* LOF_ANDROID_HYBRID_INPUT */
\t\tif (Application.platform == RuntimePlatform.Android)
\t\t{
\t\t\tInput.simulateMouseWithTouches = false;
\t\t\tbool hasPad = ReInput.controllers.joystickCount > 0;
\t\t\tpcControls = hasPad;
\t\t\tusingController = hasPad;
\t\t}
\t\telse
\t\t{
\t\t\tpcControls = true;
\t\t}
\t\tif (scr_DevManager.Instance.forceTouchControl)"""
        )
        # En Update(): en Android no saltar a modo ratón PC por Input.mousePosition; alternar mando/táctil limpiamente
        t = t.replace(
            "\t\tif (_RealMousePosition != Input.mousePosition)\n\t\t{\n\t\t\t_RealMousePosition = Input.mousePosition;\n\t\t\tcursorPosition = _RealMousePosition;\n\t\t\tusingController = false;\n\t\t}",
            """\t\tif (Application.platform != RuntimePlatform.Android && _RealMousePosition != Input.mousePosition)
\t\t{
\t\t\t_RealMousePosition = Input.mousePosition;
\t\t\tcursorPosition = _RealMousePosition;
\t\t\tusingController = false;
\t\t}
\t\tif (Application.platform == RuntimePlatform.Android)
\t\t{
\t\t\tPlayer p0 = ReInput.players.GetPlayer(0);
\t\t\tif (p0 != null && p0.GetAnyButtonDown())
\t\t\t{
\t\t\t\tpcControls = true;
\t\t\t\tusingController = true;
\t\t\t}
\t\t\telse if (Input.touchCount > 0 && pcControls && !UICamera.isOverUI)
\t\t\t{
\t\t\t\tpcControls = false;
\t\t\t\tusingController = false;
\t\t\t}
\t\t}"""
        )
    if t != orig:
        write_if_changed(ui_cs, t)

# 4s. Guarda de inicialización en scr_VideoPlayerInterface (las trazas temporales fueron eliminadas en auditoría release)
vpi_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_VideoPlayerInterface.cs")
if os.path.exists(vpi_cs):
    t = open(vpi_cs, "r", encoding="utf-8", errors="ignore").read()
    orig_vpi = t
    if "LOF_VPI_INIT_GUARD" not in t:
        t = t.replace(
            "\tpublic void PrepareForPlay(string videoName)\n\t{",
            "\tpublic void PrepareForPlay(string videoName)\n\t{\n\t\t/* LOF_VPI_INIT_GUARD */ if (!_Initialized) { Init(); }\n\t\tif (windowsVideoPlayer == null) { Debug.LogError(\"[LOF-VPI] windowsVideoPlayer null\"); return; }"
        )
    if t != orig_vpi:
        write_if_changed(vpi_cs, t)

# 4t. scr_GameManager.cs -> evitar DllNotFoundException ('user32.dll') en CheckCurrentFocus() en Android
gm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_GameManager.cs")
if os.path.exists(gm_cs):
    t = open(gm_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_NO_USER32" not in t:
        t = t.replace(
            "public bool CheckCurrentFocus()\n\t{",
            "public bool CheckCurrentFocus()\n\t{\n\t\t/* LOF_ANDROID_NO_USER32 */ if (Application.platform == RuntimePlatform.Android) return _UnityFocus;"
        )
        write_if_changed(gm_cs, t)

# 4u. Rewired/InputManager.cs + escenas -> Platform.Android + alwaysUseUnityInput: 1 (evita AppDomain::LoadAssemblyRaw en IL2CPP)
rim_cs = os.path.join(assets, "Scripts/Assembly-CSharp/Rewired/InputManager.cs")
if os.path.exists(rim_cs):
    t = open(rim_cs, "r", encoding="utf-8", errors="ignore").read()
    if "Platform.Android" not in t:
        t = t.replace(
            "\t\t\tplatform = Platform.Windows;",
            "#if UNITY_ANDROID\n\t\t\tplatform = Platform.Android;\n#else\n\t\t\tplatform = Platform.Windows;\n#endif"
        )
        write_if_changed(rim_cs, t)

import glob as _glob
for sc in _glob.glob(os.path.join(assets, "Scene", "*.unity")):
    t = open(sc, "r", encoding="utf-8", errors="surrogateescape").read()
    orig_sc = t
    if "      alwaysUseUnityInput: 0\n" in t:
        t = t.replace("      alwaysUseUnityInput: 0\n", "      alwaysUseUnityInput: 1\n")
    if "      android_supportUnknownGamepads: 0\n" in t:
        t = t.replace("      android_supportUnknownGamepads: 0\n", "      android_supportUnknownGamepads: 1\n")
    if t != orig_sc:
        open(sc, "w", encoding="utf-8", errors="surrogateescape").write(t)
        print(f"  [PATCH] {os.path.relpath(sc, assets)} (alwaysUseUnityInput=1, android_supportUnknownGamepads=1)")

# 4v. scr_Cursor.cs -> evitar DllNotFoundException ('user32.dll') en Android
cur_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Cursor.cs")
if os.path.exists(cur_cs):
    t = open(cur_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_NO_USER32_CURSOR" not in t:
        old_block = """\t[DllImport("user32.dll", CharSet = CharSet.Auto, ExactSpelling = true)]
\t[return: MarshalAs(UnmanagedType.Bool)]
\tpublic static extern bool ClipCursor(ref RECT rcClip);

\t[DllImport("user32.dll")]
\t[return: MarshalAs(UnmanagedType.Bool)]
\tpublic static extern bool GetClipCursor(out RECT rcClip);

\t[DllImport("user32.dll")]
\tprivate static extern int GetForegroundWindow();

\t[DllImport("user32.dll")]
\t[return: MarshalAs(UnmanagedType.Bool)]
\tprivate static extern bool GetWindowRect(int hWnd, ref RECT lpRect);"""
        new_block = """\t/* LOF_ANDROID_NO_USER32_CURSOR */
#if UNITY_ANDROID && !UNITY_EDITOR
\tpublic static bool ClipCursor(ref RECT rcClip) { return false; }
\tpublic static bool GetClipCursor(out RECT rcClip) { rcClip = default(RECT); return false; }
\tprivate static int GetForegroundWindow() { return 0; }
\tprivate static bool GetWindowRect(int hWnd, ref RECT lpRect) { return false; }
#else
""" + old_block + "\n#endif"
        if old_block in t:
            t = t.replace(old_block, new_block, 1)
            write_if_changed(cur_cs, t)

# 4w. scr_ResourceManager.cs -> proteger contra entradas null en listas de prefabs y PerformanceManager.instance null
rm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_ResourceManager.cs")
if os.path.exists(rm_cs):
    t = open(rm_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_NULLSAFE_RES" not in t:
        t = t.replace(
            "public GameObject GetPanelFromRes(string name)\n\t{\n\t\tif (!scr_PerformanceManager.instance.BehaveLikeIOS)\n\t\t{\n\t\t\tforeach (GameObject panelsPrefab in panelsPrefabList)\n\t\t\t{\n\t\t\t\tif (panelsPrefab.name == name)\n\t\t\t\t{\n\t\t\t\t\treturn panelsPrefab;\n\t\t\t\t}\n\t\t\t}\n\t\t}",
            "public GameObject GetPanelFromRes(string name)\n\t{\n\t\t/* LOF_ANDROID_NULLSAFE_RES */\n\t\tbool _behaveIOS = scr_PerformanceManager.instance != null && scr_PerformanceManager.instance.BehaveLikeIOS;\n\t\tif (!_behaveIOS && panelsPrefabList != null)\n\t\t{\n\t\t\tforeach (GameObject panelsPrefab in panelsPrefabList)\n\t\t\t{\n\t\t\t\tif (panelsPrefab != null && panelsPrefab.name == name)\n\t\t\t\t{\n\t\t\t\t\treturn panelsPrefab;\n\t\t\t\t}\n\t\t\t}\n\t\t}",
            1
        )
        t = t.replace(
            "if (!scr_PerformanceManager.instance.BehaveLikeIOS && (bool)obj)\n\t\t{\n\t\t\tpanelsPrefabList.Add(obj as GameObject);\n\t\t}",
            "if (!_behaveIOS && panelsPrefabList != null && (bool)obj)\n\t\t{\n\t\t\tpanelsPrefabList.Add(obj as GameObject);\n\t\t}",
            1
        )
        t = t.replace(
            "nmePrefabList.Find((GameObject n) => n.name == name)",
            "nmePrefabList.Find((GameObject n) => n != null && n.name == name)"
        )
        t = t.replace(
            "if (scr_PerformanceManager.instance.BehaveLikeIOS)\n\t\t{\n\t\t\tnmePrefabList.Clear();",
            "if (scr_PerformanceManager.instance != null && scr_PerformanceManager.instance.BehaveLikeIOS)\n\t\t{\n\t\t\tnmePrefabList.Clear();"
        )
        t = t.replace(
            "if (lootPrefabList[i].name == name)",
            "if (lootPrefabList[i] != null && lootPrefabList[i].name == name)"
        )
        t = t.replace(
            "if (name == sceneryPrefab.name)",
            "if (sceneryPrefab != null && name == sceneryPrefab.name)"
        )
    # CRÍTICO: Assets/Resources/nmes/ tiene Enemy_ID_007.prefab Y enemy_id_007.asset (colisión de stem).
    # Sin el tipo genérico <GameObject>, Resources.Load("NMES/Enemy_ID_007") devuelve el .asset (as GameObject == null),
    # rompiendo Zone 2 del Tutorial_PC Phase 4 y todas las salas con Enemy_ID_006..028!
    if 'Resources.Load("NMES/" + name) as GameObject' in t:
        t = t.replace(
            'Resources.Load("NMES/" + name) as GameObject',
            'Resources.Load<GameObject>("NMES/" + name)'
        )
    if 'Resources.Load("Panels/" + name)' in t:
        t = t.replace(
            'Resources.Load("Panels/" + name)',
            'Resources.Load<GameObject>("Panels/" + name)'
        )
    if 'Resources.Load("Panels/Tutorial/" + name)' in t:
        t = t.replace(
            'Resources.Load("Panels/Tutorial/" + name)',
            'Resources.Load<GameObject>("Panels/Tutorial/" + name)'
        )
    if t != orig:
        write_if_changed(rm_cs, t)

# 4x. scr_PerformanceManager.cs -> BehaveLikeIOS null-safe si scr_DevManager.Instance aun es null
pm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PerformanceManager.cs")
if os.path.exists(pm_cs):
    t = open(pm_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_NULLSAFE_PM" not in t:
        old_ios = "return (!scr_DevManager.Instance.forcePcInterface && isIOS) || scr_DevManager.Instance.forceIpadInterface;"
        new_ios = "/* LOF_ANDROID_NULLSAFE_PM */ return scr_DevManager.Instance != null ? ((!scr_DevManager.Instance.forcePcInterface && isIOS) || scr_DevManager.Instance.forceIpadInterface) : isIOS;"
        if old_ios in t:
            t = t.replace(old_ios, new_ios, 1)
            write_if_changed(pm_cs, t)

# 4y. Panel de Controles en Opciones -> evitar ping-pong infinito entre ControlsSettings y ControlsSettingsForController,
#     desbloquear BackButton en Android y permitir salir con Cancel/B/Escape + null-checks en ControllerInputInvertMenuAxis
ciam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/ControllerInputAssignementManager.cs")
if os.path.exists(ciam_cs):
    t = open(ciam_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_CTRL_MENU" not in t:
        t = t.replace(
            "\tprivate void Update()\n\t{\n\t\tPlayer player = ReInput.players.GetPlayer(0);\n\t\tif ((player.controllers.joystickCount == 0 || !scr_UserInput.Instance.usingController) && !_defaultConfirmationOpen && !IsAnyInputOnAssignement())\n\t\t{\n\t\t\tToggleKeyboardControlsShown();\n\t\t}\n\t}",
            """\tprivate void Update()
\t{
\t\t/* LOF_ANDROID_CTRL_MENU */
\t\tPlayer player = ReInput.players.GetPlayer(0);
\t\tif (Application.platform == RuntimePlatform.Android)
\t\t{
\t\t\tif (!_defaultConfirmationOpen && !IsAnyInputOnAssignement() && (Input.GetKeyDown(KeyCode.Escape) || (player != null && player.GetButtonDown("Cancel"))))
\t\t\t{
\t\t\t\tBackButton();
\t\t\t\treturn;
\t\t\t}
\t\t\treturn;
\t\t}
\t\tif ((player.controllers.joystickCount == 0 || !scr_UserInput.Instance.usingController) && !_defaultConfirmationOpen && !IsAnyInputOnAssignement())
\t\t{
\t\t\tToggleKeyboardControlsShown();
\t\t}
\t}""",
            1
        )
        t = t.replace(
            "\t\t\tif (_OneOrMoreNone)\n\t\t\t{\n\t\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.invalidTarget);\n\t\t\t\treturn;\n\t\t\t}",
            "\t\t\tif (_OneOrMoreNone && Application.platform != RuntimePlatform.Android)\n\t\t\t{\n\t\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.invalidTarget);\n\t\t\t\treturn;\n\t\t\t}",
            1
        )
    if t != orig:
        write_if_changed(ciam_cs, t)

pcs_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PanelControlsSettings.cs")
if os.path.exists(pcs_cs):
    t = open(pcs_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_CTRL_KB_MENU" not in t:
        t = t.replace(
            "\t\tif (scr_UserInput.Instance.usingController && !waitingInput)\n\t\t{\n\t\t\tToggleControllerControlsShown();\n\t\t}",
            """\t\t/* LOF_ANDROID_CTRL_KB_MENU */
\t\tif (Application.platform == RuntimePlatform.Android && !waitingInput && (Input.GetKeyDown(KeyCode.Escape) || (player != null && player.GetButtonDown("Cancel"))))
\t\t{
\t\t\tBackButton();
\t\t\treturn;
\t\t}
\t\tif (player.controllers.joystickCount > 0 && scr_UserInput.Instance.usingController && !waitingInput)
\t\t{
\t\t\tToggleControllerControlsShown();
\t\t}""",
            1
        )
        t = t.replace(
            "\t\t\tif (_OneOrMoreNone)\n\t\t\t{\n\t\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.invalidTarget);\n\t\t\t\treturn;\n\t\t\t}",
            "\t\t\tif (_OneOrMoreNone && Application.platform != RuntimePlatform.Android)\n\t\t\t{\n\t\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.invalidTarget);\n\t\t\t\treturn;\n\t\t\t}",
            1
        )
    if t != orig:
        write_if_changed(pcs_cs, t)

ciima_cs = os.path.join(assets, "Scripts/Assembly-CSharp/ControllerInputInvertMenuAxis.cs")
if os.path.exists(ciima_cs):
    t = open(ciima_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_INVERT_GUARD" not in t:
        t = t.replace(
            "\t\tController lastActiveController = _inputPlayer.controllers.GetLastActiveController(ControllerType.Joystick);\n\t\tControllerMap map = _inputPlayer.controllers.maps.GetMap(ControllerType.Joystick, lastActiveController.id, \"MenuCat\", \"Menu\");\n\t\tControllerMap map2 = _inputPlayer.controllers.maps.GetMap(ControllerType.Joystick, lastActiveController.id, 0, 0);\n\t\tList<ActionElementMap> list = new List<ActionElementMap>();\n\t\tlist.AddRange(map.GetElementMapsWithAction(_menuAction.id));\n\t\tlist.AddRange(map2.GetElementMapsWithAction(_movementAction.id));\n\t\tlist.AddRange(map2.GetElementMapsWithAction(_aimAction.id));",
            """\t\t/* LOF_ANDROID_INVERT_GUARD */
\t\tController lastActiveController = _inputPlayer.controllers.GetLastActiveController(ControllerType.Joystick);
\t\tif (lastActiveController == null && _inputPlayer.controllers.joystickCount > 0) lastActiveController = _inputPlayer.controllers.Joysticks[0];
\t\tif (lastActiveController == null) return;
\t\tControllerMap map = _inputPlayer.controllers.maps.GetMap(ControllerType.Joystick, lastActiveController.id, "MenuCat", "Menu");
\t\tControllerMap map2 = _inputPlayer.controllers.maps.GetMap(ControllerType.Joystick, lastActiveController.id, 0, 0);
\t\tList<ActionElementMap> list = new List<ActionElementMap>();
\t\tif (map != null && _menuAction != null) list.AddRange(map.GetElementMapsWithAction(_menuAction.id));
\t\tif (map2 != null && _movementAction != null) list.AddRange(map2.GetElementMapsWithAction(_movementAction.id));
\t\tif (map2 != null && _aimAction != null) list.AddRange(map2.GetElementMapsWithAction(_aimAction.id));""",
            1
        )
        write_if_changed(ciima_cs, t)

# 4z. scr_UIKeyRewired.cs -> soportar tambien flechas (D-pad digital en mandos Android) en GetAxis
ukr_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_UIKeyRewired.cs")
if os.path.exists(ukr_cs):
    t = open(ukr_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_DPAD_KEYS" not in t:
        t = t.replace(
            "\tprivate static float GetAxis(string name)\n\t{\n\t\tfloat actionAxis = GetActionAxis(name);\n\t\tif (name == UICamera.list[0].horizontalAxisName)\n\t\t{\n\t\t\treturn Input.GetAxis(name) + actionAxis;\n\t\t}\n\t\tif (name == UICamera.list[0].verticalAxisName)\n\t\t{\n\t\t\treturn Input.GetAxis(name) + actionAxis;\n\t\t}\n\t\treturn Input.GetAxis(name);\n\t}",
            """\tprivate static float GetAxis(string name)
\t{
\t\t/* LOF_ANDROID_DPAD_KEYS */
\t\tfloat actionAxis = GetActionAxis(name);
\t\tif (name == UICamera.list[0].horizontalAxisName)
\t\t{
\t\t\tfloat keyH = (Input.GetKey(KeyCode.RightArrow) ? 1f : 0f) - (Input.GetKey(KeyCode.LeftArrow) ? 1f : 0f);
\t\t\treturn Mathf.Clamp(Input.GetAxis(name) + actionAxis + keyH, -1f, 1f);
\t\t}
\t\tif (name == UICamera.list[0].verticalAxisName)
\t\t{
\t\t\tfloat keyV = (Input.GetKey(KeyCode.UpArrow) ? 1f : 0f) - (Input.GetKey(KeyCode.DownArrow) ? 1f : 0f);
\t\t\treturn Mathf.Clamp(Input.GetAxis(name) + actionAxis + keyV, -1f, 1f);
\t\t}
\t\treturn Input.GetAxis(name);
\t}""",
            1
        )
        write_if_changed(ukr_cs, t)

# 4aa. scr_CameraScript.cs + scr_IntroCameraScript.cs -> desactivar post-efectos PC pesados/dummy en Android (SSAO, Tonemapping, NoiseAndGrain, DoF, etc.), manteniendo Bloom
cam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_CameraScript.cs")
if os.path.exists(cam_cs):
    t = open(cam_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_POSTFX" not in t:
        t = t.replace(
            "\t\tif (scr_PerformanceManager.instance.BehaveLikeIOS || noPostEffect)\n\t\t{\n\t\t\tfog.enabled = false;",
            "\t\t/* LOF_ANDROID_POSTFX */\n\t\tif (scr_PerformanceManager.instance.BehaveLikeIOS || noPostEffect || Application.platform == RuntimePlatform.Android)\n\t\t{\n\t\t\tfog.enabled = false;",
            1
        )
        old_pe = """\t\tint postEffectQuality = scr_PerformanceManager.instance.GetPostEffectQuality();
\t\tmotionBlur.enabled = option.motionBlur && postEffectQuality > 1;
\t\tfog.enabled = option.globalFog && scr_PerformanceManager.instance.GetFog();
\t\tdepthOfField.enabled = option.depthOfField && postEffectQuality > 0;
\t\tssao.enabled = option.SSAO && postEffectQuality > 1;
\t\tbloom.enabled = option.bloom && postEffectQuality > 1;
\t\tantiAliasing.enabled = option.antialiasing && scr_PerformanceManager.instance.GetAntiAliasing();
\t\ttoneMapping.enabled = option.toneMapping && postEffectQuality > 0;
\t\tnoiseAndGrain.enabled = option.noiseAndGrain && postEffectQuality > 1;
\t\tcontrastEnhance.enabled = option.contrastEnhance && postEffectQuality > 0;"""
        new_pe = """\t\tint postEffectQuality = scr_PerformanceManager.instance.GetPostEffectQuality();
\t\tif (Application.platform == RuntimePlatform.Android)
\t\t{
\t\t\tif (motionBlur != null) motionBlur.enabled = false;
\t\t\tif (fog != null) fog.enabled = false;
\t\t\tif (depthOfField != null) depthOfField.enabled = false;
\t\t\tif (ssao != null) ssao.enabled = false;
\t\t\tif (antiAliasing != null) antiAliasing.enabled = false;
\t\t\tif (toneMapping != null) toneMapping.enabled = option.toneMapping && postEffectQuality > 0;
\t\t\tif (noiseAndGrain != null) noiseAndGrain.enabled = false;
\t\t\tif (contrastEnhance != null) contrastEnhance.enabled = false;
\t\t\tif (bloom != null) bloom.enabled = option.bloom && postEffectQuality > 1;
\t\t}
\t\telse
\t\t{
\t\t\tmotionBlur.enabled = option.motionBlur && postEffectQuality > 1;
\t\t\tfog.enabled = option.globalFog && scr_PerformanceManager.instance.GetFog();
\t\t\tdepthOfField.enabled = option.depthOfField && postEffectQuality > 0;
\t\t\tssao.enabled = option.SSAO && postEffectQuality > 1;
\t\t\tbloom.enabled = option.bloom && postEffectQuality > 1;
\t\t\tantiAliasing.enabled = option.antialiasing && scr_PerformanceManager.instance.GetAntiAliasing();
\t\t\ttoneMapping.enabled = option.toneMapping && postEffectQuality > 0;
\t\t\tnoiseAndGrain.enabled = option.noiseAndGrain && postEffectQuality > 1;
\t\t\tcontrastEnhance.enabled = option.contrastEnhance && postEffectQuality > 0;
\t\t}"""
        if old_pe in t:
            t = t.replace(old_pe, new_pe, 1)
    if t != orig:
        write_if_changed(cam_cs, t)

icam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_IntroCameraScript.cs")
if os.path.exists(icam_cs):
    t = open(icam_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_INTRO_POSTFX_V2" not in t:
        write_if_changed(icam_cs, """// LOF_ANDROID_INTRO_POSTFX_V2: mantener toneMapping (exposure 1.75) y bloom (2.43) activos en Android como en PC
using UnityEngine;
using UnityStandardAssets.ImageEffects;

public class scr_IntroCameraScript : MonoBehaviour
{
\t[Header("Post-Effects")]
\tpublic ScreenSpaceAmbientOcclusion ssao;
\tpublic Bloom bloom;
\tpublic Antialiasing antiAliasing;
\tpublic DepthOfField depthOfField;
\tpublic GlobalFog fog;
\tpublic MotionBlur motionBlur;
\tpublic Tonemapping toneMapping;
\tpublic NoiseAndGrain noiseAndGrain;
\tpublic ContrastEnhance contrastEnhance;

\tprivate void Start()
\t{
\t\tif (scr_PerformanceManager.instance != null && scr_PerformanceManager.instance.BehaveLikeIOS)
\t\t{
\t\t\tif (fog != null) fog.enabled = false;
\t\t\tif (ssao != null) ssao.enabled = false;
\t\t\tif (bloom != null) bloom.enabled = false;
\t\t\tif (motionBlur != null) motionBlur.enabled = false;
\t\t\tif (antiAliasing != null) antiAliasing.enabled = false;
\t\t\tif (depthOfField != null) depthOfField.enabled = false;
\t\t\tif (contrastEnhance != null) contrastEnhance.enabled = false;
\t\t\tif (noiseAndGrain != null) noiseAndGrain.enabled = false;
\t\t\tif (toneMapping != null) toneMapping.enabled = false;
\t\t}
\t\telse if (Application.platform == RuntimePlatform.Android)
\t\t{
\t\t\tif (fog != null) fog.enabled = false;
\t\t\tif (ssao != null) ssao.enabled = false;
\t\t\tif (motionBlur != null) motionBlur.enabled = false;
\t\t\tif (antiAliasing != null) antiAliasing.enabled = false;
\t\t\tif (depthOfField != null) depthOfField.enabled = false;
\t\t\tif (contrastEnhance != null) contrastEnhance.enabled = false;
\t\t\tif (noiseAndGrain != null) noiseAndGrain.enabled = false;
\t\t\t// Mantener toneMapping y bloom habilitados para conservar la exposición 1.75x y brillo de la intro PC
\t\t}
\t}
}
""")

# 4ab. scr_PanelVolumes.cs -> traza + fallback seguro en OpenControlsSettings() para no dejar nunca pantalla bloqueada
pv_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PanelVolumes.cs")
if os.path.exists(pv_cs):
    t = open(pv_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_OPEN_CTRL" not in t:
        old_oc = """\tpublic void OpenControlsSettings()
\t{
\t\tif (scr_PanelManager.Instance.LockButtons())
\t\t{
\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.menuButton);
\t\t\tscr_PanelManager.Instance.HideThisPanel("Options");
\t\t\tif (scr_UserInput.Instance.usingController)
\t\t\t{
\t\t\t\tscr_PanelManager.Instance.GetOrAddPanel("ControlsSettingsForController");
\t\t\t}
\t\t\telse
\t\t\t{
\t\t\t\tscr_PanelManager.Instance.GetOrAddPanel("ControlsSettings");
\t\t\t}
\t\t}
\t}"""
        new_oc = """\tpublic void OpenControlsSettings()
\t{
\t\t/* LOF_ANDROID_OPEN_CTRL */
\t\tif (scr_PanelManager.Instance.LockButtons())
\t\t{
\t\t\tLoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.menuButton);
\t\t\tbool useCtrl = scr_UserInput.Instance != null && scr_UserInput.Instance.usingController;
\t\t\tstring targetPanel = useCtrl ? "ControlsSettingsForController" : "ControlsSettings";
\t\t\tscr_PanelManager.Instance.HideThisPanel("Options");
\t\t\tUIPanel opened = null;
\t\t\ttry
\t\t\t{
\t\t\t\topened = scr_PanelManager.Instance.GetOrAddPanel(targetPanel);
\t\t\t}
\t\t\tcatch (System.Exception ex)
\t\t\t{
\t\t\t\tDebug.LogError("[LOF-CTRL] Exception opening " + targetPanel + ": " + ex);
\t\t\t}
\t\t\tif (opened == null)
\t\t\t{
\t\t\t\tscr_PanelManager.Instance.UnhidePanel("Options");
\t\t\t}
\t\t}
\t}"""
        if old_oc in t:
            t = t.replace(old_oc, new_oc, 1)
            write_if_changed(pv_cs, t)

# 4ac. Carga síncrona aditiva de Tutorial_PC en Android (LOF_TUTO_SYNC_V2)
ts_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_TutorialState.cs")
if os.path.exists(ts_cs):
    t = open(ts_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_TUTO_SYNC_V2" not in t:
        t = t.replace(
            'yield return Application.LoadLevelAdditiveAsync("Tutorial_PC");',
            'UnityEngine.SceneManagement.SceneManager.LoadScene("Tutorial_PC", UnityEngine.SceneManagement.LoadSceneMode.Additive); /* LOF_TUTO_SYNC_V2 */',
            1
        )
        write_if_changed(ts_cs, t)
# 4ad. scr_UserInput.cs ("basicAttack" -> "BasicAttack") + UpdateInputSpriteAccordingToAction.cs (glifos Xbox en Android)
ui_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_UserInput.cs")
if os.path.exists(ui_cs):
    t = open(ui_cs, "r", encoding="utf-8", errors="ignore").read()
    if 'GetButton("basicAttack")' in t:
        t = t.replace('GetButton("basicAttack")', 'GetButton("BasicAttack")')
        write_if_changed(ui_cs, t)

uispr_cs = os.path.join(assets, "Scripts/Assembly-CSharp/UpdateInputSpriteAccordingToAction.cs")
if os.path.exists(uispr_cs):
    t = open(uispr_cs, "r", encoding="utf-8", errors="ignore").read()
    if "lastActiveController.hardwareTypeGuid" in t:
        t = t.replace(
            "bool isUnknownPad = (lastActiveController.hardwareTypeGuid == System.Guid.Empty);",
            "Joystick lastJoy = lastActiveController as Joystick; bool isUnknownPad = (lastJoy != null && lastJoy.hardwareTypeGuid == System.Guid.Empty);"
        )
        write_if_changed(uispr_cs, t)
    if "LOF_ANDROID_XBOX_GLYPHS_V3" not in t:
        old_g = 'string text4 = firstElementMapWithAction.elementIdentifierName.Replace(" +", string.Empty).Replace(" -", string.Empty).Replace(" ", "_");'
        new_g = '''/* LOF_ANDROID_XBOX_GLYPHS_V3 */
\t\tstring text4 = firstElementMapWithAction.elementIdentifierName.Replace(" +", string.Empty).Replace(" -", string.Empty).Replace(" ", "_");
\t\tif (Application.platform == RuntimePlatform.Android && text3 != "playstation")
\t\t{
\t\t\ttext3 = "xbox";
\t\t\tJoystick lastJoy = lastActiveController as Joystick; bool isUnknownPad = (lastJoy != null && lastJoy.hardwareTypeGuid == System.Guid.Empty);
\t\t\tif (isUnknownPad)
\t\t\t{
\t\t\t\tswitch (text4)
\t\t\t\t{
\t\t\t\tcase "Button_0": text4 = "A"; break;
\t\t\t\tcase "Button_1": text4 = "B"; break;
\t\t\t\tcase "Button_2": text4 = "X"; break;
\t\t\t\tcase "Button_3": text4 = "Y"; break;
\t\t\t\tcase "Button_4": text4 = "Left_Shoulder"; break;
\t\t\t\tcase "Button_5": text4 = "Right_Shoulder"; break;
\t\t\t\tcase "Button_6": text4 = "Back"; break;
\t\t\t\tcase "Button_7": text4 = "Menu"; break;
\t\t\t\tcase "Button_8": text4 = "Back"; break;
\t\t\t\tcase "Button_9": text4 = "Left_Stick_Button"; break;
\t\t\t\tcase "Button_10": text4 = "Menu"; break;
\t\t\t\tcase "Axis_0": text4 = "Left_Stick_X"; break;
\t\t\t\tcase "Axis_1": text4 = "Left_Stick_Y"; break;
\t\t\t\tcase "Axis_2": text4 = "Right_Stick_X"; break;
\t\t\t\tcase "Axis_3": text4 = "Right_Stick_Y"; break;
\t\t\t\tcase "Axis_4": text4 = "D-Pad_Left"; break;
\t\t\t\tcase "Axis_5": text4 = "D-Pad_Up"; break;
\t\t\t\t}
\t\t\t}
\t\t\telse
\t\t\t{
\t\t\t\t// En mandos Android reconocidos por Rewired, Button 1..4 son 1-indexados (1=A, 2=B, 3=X, 4=Y)
\t\t\t\tswitch (text4)
\t\t\t\t{
\t\t\t\tcase "Button_1": text4 = "A"; break;
\t\t\t\tcase "Button_2": text4 = "B"; break;
\t\t\t\tcase "Button_3": text4 = "X"; break;
\t\t\t\tcase "Button_4": text4 = "Y"; break;
\t\t\t\tcase "L1": case "Left_Bumper": case "Left_Shoulder_Button": text4 = "Left_Shoulder"; break;
\t\t\t\tcase "R1": case "Right_Bumper": case "Right_Shoulder_Button": text4 = "Right_Shoulder"; break;
\t\t\t\tcase "L2": case "Left_Trigger_Axis": text4 = "Left_Trigger"; break;
\t\t\t\tcase "R2": case "Right_Trigger_Axis": text4 = "Right_Trigger"; break;
\t\t\t\tcase "L3": text4 = "Left_Stick_Button"; break;
\t\t\t\tcase "R3": text4 = "Right_Stick_Button"; break;
\t\t\t\tcase "Start": case "Options": text4 = "Menu"; break;
\t\t\t\tcase "Select": case "Share": text4 = "Back"; break;
\t\t\t\t}
\t\t\t}
\t\t}'''
        if old_g in t:
            t = t.replace(old_g, new_g, 1)
            write_if_changed(uispr_cs, t)

# 4ae. UICamera.cs + scr_UIKeyBindingRewired.cs -> evitar que Start (Return) dispare Submit en TitleScreen, asegurar Start->Pause y normalizar glifos Xbox
uicam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/UICamera.cs")
if os.path.exists(uicam_cs):
    t = open(uicam_cs, "r", encoding="utf-8", errors="ignore").read()
    bad_field = "public bool useTouch = true;\n\t\t\tif (Application.platform == RuntimePlatform.Android) { submitKey0 = KeyCode.None; } /* LOF_ANDROID_NO_RETURN_SUBMIT */"
    if bad_field in t:
        t = t.replace(bad_field, "public bool useTouch = true;", 1)
    if "LOF_ANDROID_NO_RETURN_SUBMIT" not in t:
        old_aw = "\t\t\tuseTouch = true;\n\t\t\tif (Application.platform == RuntimePlatform.IPhonePlayer)"
        new_aw = "\t\t\tuseTouch = true;\n\t\t\tif (Application.platform == RuntimePlatform.Android) { submitKey0 = KeyCode.None; } /* LOF_ANDROID_NO_RETURN_SUBMIT */\n\t\t\tif (Application.platform == RuntimePlatform.IPhonePlayer)"
        if old_aw in t:
            t = t.replace(old_aw, new_aw, 1)
    write_if_changed(uicam_cs, t)

uikb_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_UIKeyBindingRewired.cs")
if os.path.exists(uikb_cs):
    t = open(uikb_cs, "r", encoding="utf-8", errors="ignore").read()
    if "lastActiveController.hardwareTypeGuid" in t:
        t = t.replace(
            "bool isUnknownPad = (lastActiveController.hardwareTypeGuid == System.Guid.Empty);",
            "Joystick lastJoy = lastActiveController as Joystick; bool isUnknownPad = (lastJoy != null && lastJoy.hardwareTypeGuid == System.Guid.Empty);"
        )
    if "rewiredAction == ActionType.Pause" in t:
        t = t.replace("rewiredAction == ActionType.Pause", '_userInput.GetActionNameFromType(rewiredAction) == "Pause"')
    if "LOF_ANDROID_START_OPTIONS" not in t:
        old_kb = "bool flag = Input.GetKeyDown(keyCode) || player.GetButtonDown(_userInput.GetActionNameFromType(rewiredAction));"
        new_kb = """bool flag = Input.GetKeyDown(keyCode) || player.GetButtonDown(_userInput.GetActionNameFromType(rewiredAction));
\t\t\t/* LOF_ANDROID_START_OPTIONS */
\t\t\tif (!flag && Application.platform == RuntimePlatform.Android && _userInput.GetActionNameFromType(rewiredAction) == "Pause")
\t\t\t{
\t\t\t\tflag = Input.GetKeyDown(KeyCode.JoystickButton10) || Input.GetKeyDown(KeyCode.JoystickButton7) || Input.GetKeyDown(KeyCode.Menu);
\t\t\t}"""
        if old_kb in t:
            t = t.replace(old_kb, new_kb, 1)
    if "LOF_ANDROID_UIKB_GLYPHS_V1" not in t:
        old_uikb_icon = """\t\tif (lastActiveController == null)
\t\t{
\t\t\treturn;
\t\t}
\t\tstring text = lastActiveController.hardwareName.ToLower();
\t\tstring text2 = "default";
\t\tif (text.Contains("playstation"))
\t\t{
\t\t\ttext2 = "playstation";
\t\t}
\t\telse if (text.Contains("xbox") || text.Contains("xinput"))
\t\t{
\t\t\ttext2 = "xbox";
\t\t}
\t\tstring text3 = firstElementMapWithAction.elementIdentifierName.Replace(" +", string.Empty).Replace(" -", string.Empty).Replace(" ", "_");
\t\tstring text4 = "Controller_Button_" + text3 + "_" + text2;
\t\tif (actionSprite.atlas.GetListOfSprites(text4).size > 0)
\t\t{
\t\t\tactionSprite.spriteName = text4;
\t\t}
\t\telse
\t\t{
\t\t\tactionSprite.spriteName = "Controller_Button_" + text3 + "_default";
\t\t\tif (actionSprite.atlas.GetListOfSprites(text4).size == 0)
\t\t\t{
\t\t\t\ttext4 = "Controller_Button_Unknown_default";
\t\t\t\t_IsUnknownElement = true;
\t\t\t}
\t\t}
\t\tif (_IsUnknownElement)
\t\t{
\t\t\tif (!_unknownElementLabel)
\t\t\t{
\t\t\t\tGenerateUnknownElementLabel();
\t\t\t}
\t\t\t_unknownElementLabel.text = firstElementMapWithAction.elementIdentifierName;
\t\t}
\t\telse if (_IsUnknownElement)
\t\t{
\t\t\t_unknownElementLabel.text = string.Empty;
\t\t}"""
        new_uikb_icon = """\t\t/* LOF_ANDROID_UIKB_GLYPHS_V1 */
\t\tif (lastActiveController == null || firstElementMapWithAction == null)
\t\t{
\t\t\treturn;
\t\t}
\t\tstring text = lastActiveController.hardwareName.ToLower();
\t\tstring text2 = "default";
\t\tif (text.Contains("playstation") || text.Contains("sony"))
\t\t{
\t\t\ttext2 = "playstation";
\t\t}
\t\telse if (text.Contains("xbox") || text.Contains("xinput"))
\t\t{
\t\t\ttext2 = "xbox";
\t\t}
\t\tstring text3 = firstElementMapWithAction.elementIdentifierName.Replace(" +", string.Empty).Replace(" -", string.Empty).Replace(" ", "_");
\t\tif (Application.platform == RuntimePlatform.Android && text2 != "playstation")
\t\t{
\t\t\ttext2 = "xbox";
\t\t\tJoystick lastJoy = lastActiveController as Joystick; bool isUnknownPad = (lastJoy != null && lastJoy.hardwareTypeGuid == System.Guid.Empty);
\t\t\tif (isUnknownPad)
\t\t\t{
\t\t\t\tswitch (text3)
\t\t\t\t{
\t\t\t\tcase "Button_0": text3 = "A"; break;
\t\t\t\tcase "Button_1": text3 = "B"; break;
\t\t\t\tcase "Button_2": text3 = "X"; break;
\t\t\t\tcase "Button_3": text3 = "Y"; break;
\t\t\t\tcase "Button_4": text3 = "Left_Shoulder"; break;
\t\t\t\tcase "Button_5": text3 = "Right_Shoulder"; break;
\t\t\t\tcase "Button_6": text3 = "Back"; break;
\t\t\t\tcase "Button_7": text3 = "Menu"; break;
\t\t\t\tcase "Button_8": text3 = "Back"; break;
\t\t\t\tcase "Button_9": text3 = "Left_Stick_Button"; break;
\t\t\t\tcase "Button_10": text3 = "Menu"; break;
\t\t\t\t}
\t\t\t}
\t\t\telse
\t\t\t{
\t\t\t\tswitch (text3)
\t\t\t\t{
\t\t\t\tcase "Button_1": text3 = "A"; break;
\t\t\t\tcase "Button_2": text3 = "B"; break;
\t\t\t\tcase "Button_3": text3 = "X"; break;
\t\t\t\tcase "Button_4": text3 = "Y"; break;
\t\t\t\tcase "L1": case "Left_Bumper": case "Left_Shoulder_Button": text3 = "Left_Shoulder"; break;
\t\t\t\tcase "R1": case "Right_Bumper": case "Right_Shoulder_Button": text3 = "Right_Shoulder"; break;
\t\t\t\tcase "L2": case "Left_Trigger_Axis": text3 = "Left_Trigger"; break;
\t\t\t\tcase "R2": case "Right_Trigger_Axis": text3 = "Right_Trigger"; break;
\t\t\t\tcase "L3": text3 = "Left_Stick_Button"; break;
\t\t\t\tcase "R3": text3 = "Right_Stick_Button"; break;
\t\t\t\tcase "Start": case "Options": text3 = "Menu"; break;
\t\t\t\tcase "Select": case "Share": text3 = "Back"; break;
\t\t\t\t}
\t\t\t}
\t\t}
\t\t_IsUnknownElement = false;
\t\tstring text4 = "Controller_Button_" + text3 + "_" + text2;
\t\tif (actionSprite.atlas.GetListOfSprites(text4).size > 0)
\t\t{
\t\t\tactionSprite.spriteName = text4;
\t\t}
\t\telse
\t\t{
\t\t\tstring textDef = "Controller_Button_" + text3 + "_default";
\t\t\tif (actionSprite.atlas.GetListOfSprites(textDef).size > 0)
\t\t\t{
\t\t\t\tactionSprite.spriteName = textDef;
\t\t\t}
\t\t\telse
\t\t\t{
\t\t\t\tactionSprite.spriteName = "Controller_Button_Unknown_default";
\t\t\t\t_IsUnknownElement = true;
\t\t\t}
\t\t}
\t\tif (_IsUnknownElement)
\t\t{
\t\t\tif (!_unknownElementLabel)
\t\t\t{
\t\t\t\tGenerateUnknownElementLabel();
\t\t\t}
\t\t\t_unknownElementLabel.text = firstElementMapWithAction.elementIdentifierName;
\t\t}
\t\telse if (_unknownElementLabel != null)
\t\t{
\t\t\t_unknownElementLabel.text = string.Empty;
\t\t}"""
        if old_uikb_icon in t:
            t = t.replace(old_uikb_icon, new_uikb_icon, 1)
    write_if_changed(uikb_cs, t)

# 4af. scr_ExitButton.cs (permitir Teleport con mando en Android sin romper tactil!), scr_AggroCylinder.cs (null-safe) y scr_TalentTree* (anti pantalla negra)
eb_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_ExitButton.cs")
if os.path.exists(eb_cs):
    t = open(eb_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_EXIT_CONTROLLER_V2" not in t:
        # Mantener _IsMobile = true en Android (para que OnPress tactil no sea pisado por ProcessKeyboard),
        # pero activar ProcessKeyboard cuando se esta usando mando!
        t = t.replace(
            "if (!scr_GOList.Instance.GetCurrentAvatarScript().isInHardToKillMode && !_IsMobile)",
            "/* LOF_ANDROID_EXIT_CONTROLLER_V2 */ if (!scr_GOList.Instance.GetCurrentAvatarScript().isInHardToKillMode && (!_IsMobile || scr_UserInput.Instance.usingController))",
            1
        )
        write_if_changed(eb_cs, t)

ac_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_AggroCylinder.cs")
if os.path.exists(ac_cs):
    t = open(ac_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_AGGRO_NULLSAFE_V2" not in t:
        t = t.replace(
            "\t\t\tfor (int i = 0; i < nmeListToSpawn.Count; i++)\n\t\t\t{\n\t\t\t\tscr_NmeMain nmeScriptFromRes = scr_ResourceManager.Instance.GetNmeScriptFromRes(nmeListToSpawn[i].nameForLoading);\n\t\t\t\tm_NmeList.Add(nmeScriptFromRes);\n\t\t\t}",
            """\t\t\t/* LOF_ANDROID_AGGRO_NULLSAFE_V2 */
\t\t\tfor (int i = 0; i < nmeListToSpawn.Count; i++)
\t\t\t{
\t\t\t\tscr_NmeMain nmeScriptFromRes = scr_ResourceManager.Instance.GetNmeScriptFromRes(nmeListToSpawn[i].nameForLoading);
\t\t\t\tif (nmeScriptFromRes != null) { m_NmeList.Add(nmeScriptFromRes); }
\t\t\t\telse { Debug.LogError("[LOF-AGGRO] Missing tutorial enemy prefab: " + nmeListToSpawn[i].nameForLoading); nmeListToSpawn.RemoveAt(i); i--; }
\t\t\t}""",
            1
        ).replace(
            "\t\t\tscr_NmeMain nmeScriptFromRes2 = scr_ResourceManager.Instance.GetNmeScriptFromRes(nmeListToSpawn[j].nameForLoading);\n\t\t\tif (nmeScriptFromRes2.generalParameters.creatureType == creatureTypeEnum.miniboss)",
            """\t\t\tscr_NmeMain nmeScriptFromRes2 = scr_ResourceManager.Instance.GetNmeScriptFromRes(nmeListToSpawn[j].nameForLoading);
\t\t\tif (nmeScriptFromRes2 == null) { Debug.LogError("[LOF-AGGRO] Missing enemy prefab: " + nmeListToSpawn[j].nameForLoading); nmeListToSpawn.RemoveAt(j); j--; continue; }
\t\t\tif (nmeScriptFromRes2.generalParameters.creatureType == creatureTypeEnum.miniboss)""",
            1
        )
        write_if_changed(ac_cs, t)

ttb_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_TalentTree_BackToMainTree.cs")
if os.path.exists(ttb_cs):
    t = open(ttb_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_NULLSAFE_TWEEN" not in t:
        t = t.replace(
            "scaleTweenPlayer.tweenTarget = ",
            "/* LOF_ANDROID_NULLSAFE_TWEEN */ if (scaleTweenPlayer != null) scaleTweenPlayer.tweenTarget = "
        ).replace(
            "scaleTweenPlayer.enabled = ",
            "if (scaleTweenPlayer != null) scaleTweenPlayer.enabled = "
        ).replace(
            "scaleTweenPlayer.tweenGroup = ",
            "if (scaleTweenPlayer != null) scaleTweenPlayer.tweenGroup = "
        )
        write_if_changed(ttb_cs, t)

tt_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_TalentTree.cs")
if os.path.exists(tt_cs):
    t = open(tt_cs, "r", encoding="utf-8", errors="ignore").read()
    if "LOF_ANDROID_TALENT_SAFE" not in t:
        old_cf = """\tprivate IEnumerator ComeFromRelicHudButtonCo(scr_Relic newRelic)
\t{
\t\trelicPanel_Params.isFromRelicHudButton = true;
\t\tInit();
\t\tGoToRelic(newRelic);
\t\tSetBackButton(false);
\t\tSetControllerAcceptButton(false);
\t\tSetResumeButton(true);
\t\tSetBackToPauseButton(false);
\t\tresumeButton.GetComponent<scr_UIKeyBindingRewired>().rewiredAction = ActionType.MenuCancel;
\t\tyield return null;
\t\tyield return null;
\t\tyield return null;
\t\tscr_PanelManager.Instance.EnableSuperBlackScreen(false);
\t}"""
        new_cf = """\tprivate IEnumerator ComeFromRelicHudButtonCo(scr_Relic newRelic)
\t{
\t\t/* LOF_ANDROID_TALENT_SAFE */
\t\trelicPanel_Params.isFromRelicHudButton = true;
\t\ttry
\t\t{
\t\t\tInit();
\t\t\tGoToRelic(newRelic);
\t\t\tSetBackButton(false);
\t\t\tSetControllerAcceptButton(false);
\t\t\tSetResumeButton(true);
\t\t\tSetBackToPauseButton(false);
\t\t\tif (resumeButton != null)
\t\t\t{
\t\t\t\tvar kb = resumeButton.GetComponent<scr_UIKeyBindingRewired>();
\t\t\t\tif (kb != null) kb.rewiredAction = ActionType.MenuCancel;
\t\t\t}
\t\t}
\t\tcatch (System.Exception ex)
\t\t{
\t\t\tDebug.LogError("[LOF-TALENT] ComeFromRelicHudButtonCo error: " + ex);
\t\t}
\t\tyield return null;
\t\tyield return null;
\t\tyield return null;
\t\tscr_PanelManager.Instance.EnableSuperBlackScreen(false);
\t}"""
        if old_cf in t:
            t = t.replace(old_cf, new_cf, 1)
            write_if_changed(tt_cs, t)
PYEOF

# 4r. Bootstrap Android ligero (CultureInfo.InvariantCulture + FPS 60Hz + vSync=0 + Rewired Android Gamepad/D-pad/Y-axis fixer)
cat <<'EOF' > "$ASSETS/Scripts/PortAndroid/AndroidPortBootstrap.cs"
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using Rewired;
using UnityEngine;
using UnityEngine.SceneManagement;

public class AndroidPortTicker : MonoBehaviour
{
    private int _f;
    private readonly HashSet<int> _fixedJoys = new HashSet<int>();
    private bool _hooked;

    private void Update()
    {
        _f++;
        if (ReInput.isReady)
        {
            if (!_hooked)
            {
                _hooked = true;
                ReInput.ControllerConnectedEvent += OnControllerConnected;
                ReInput.ControllerDisconnectedEvent += OnControllerDisconnected;
                FixAllJoysticks();
            }
            else if (_f % 120 == 0)
            {
                FixAllJoysticks();
            }
        }
    }

    private void OnDestroy()
    {
        if (_hooked)
        {
            ReInput.ControllerConnectedEvent -= OnControllerConnected;
            ReInput.ControllerDisconnectedEvent -= OnControllerDisconnected;
        }
    }

    private void OnControllerConnected(ControllerStatusChangedEventArgs args)
    {
        if (args.controllerType == ControllerType.Joystick)
        {
            _fixedJoys.Remove(args.controllerId);
            FixAllJoysticks();
            LoFTouchGamepad.NotifyGamepadChanged();
        }
    }

    private void OnControllerDisconnected(ControllerStatusChangedEventArgs args)
    {
        if (args.controllerType == ControllerType.Joystick)
        {
            _fixedJoys.Remove(args.controllerId);
            LoFTouchGamepad.NotifyGamepadChanged();
        }
    }

    private void FixAllJoysticks()
    {
        if (!ReInput.isReady || ReInput.players == null) return;
        Player p0 = ReInput.players.GetPlayer(0);
        if (p0 == null) return;
        foreach (Joystick joy in p0.controllers.Joysticks)
        {
            if (joy == null || _fixedJoys.Contains(joy.id)) continue;
            _fixedJoys.Add(joy.id);
            ConfigureAndroidJoystick(p0, joy);
        }
    }

    private static void AddAxis(ControllerMap map, int elemId, string actionName, bool invert)
    {
        if (map == null || elemId < 0) return;
        InputAction act = ReInput.mapping.GetAction(actionName);
        if (act == null) return;
        try
        {
            var existing = map.GetElementMapsWithAction(act.id);
            if (existing != null)
            {
                foreach (ActionElementMap aem in existing)
                {
                    if (aem != null && aem.elementType == ControllerElementType.Axis && aem.elementIdentifierId == elemId)
                    {
                        aem.invert = invert;
                        return;
                    }
                }
            }
            map.ReplaceOrCreateElementMap(new ElementAssignment(
                ControllerType.Joystick,
                ControllerElementType.Axis,
                elemId,
                AxisRange.Full,
                KeyCode.None,
                ModifierKeyFlags.None,
                act.id,
                Pole.Positive,
                invert
            ));
        }
        catch (System.Exception ex)
        {
            Debug.LogWarning("[LOF-PAD] AddAxis(" + actionName + ", " + elemId + "): " + ex.Message);
        }
    }

    private static void AddButton(ControllerMap map, int elemId, string actionName)
    {
        if (map == null || elemId < 0) return;
        InputAction act = ReInput.mapping.GetAction(actionName);
        if (act == null) return;
        try
        {
            var existing = map.GetElementMapsWithAction(act.id);
            if (existing != null)
            {
                foreach (ActionElementMap aem in existing)
                {
                    if (aem != null && aem.elementType == ControllerElementType.Button && aem.elementIdentifierId == elemId)
                        return;
                }
            }
            map.ReplaceOrCreateElementMap(new ElementAssignment(
                ControllerType.Joystick,
                ControllerElementType.Button,
                elemId,
                AxisRange.Full,
                KeyCode.None,
                ModifierKeyFlags.None,
                act.id,
                Pole.Positive,
                false
            ));
        }
        catch (System.Exception ex)
        {
            Debug.LogWarning("[LOF-PAD] AddButton(" + actionName + ", " + elemId + "): " + ex.Message);
        }
    }

    private static void ConfigureAndroidJoystick(Player p0, Joystick joy)
    {
        bool isUnknown = (joy.hardwareTypeGuid == System.Guid.Empty);

        ControllerMap menuMap = p0.controllers.maps.GetMap(ControllerType.Joystick, joy.id, "MenuCat", "Menu");
        ControllerMap defMap = p0.controllers.maps.GetMap(ControllerType.Joystick, joy.id, 0, 0);

        if (menuMap != null) menuMap.enabled = true;
        if (defMap != null) defMap.enabled = true;

        // 1. Corregir eje Y invertido en Unity Android Input (arriba=-1, abajo=+1 -> invertir para que arriba=+1)
        if (isUnknown)
        {
            // En Rewired Unknown Controller (verificado en Start.unity): ejes = 0..N, botones = 32 + idx
            System.Func<int, int> B = (idx) => (idx >= 0 && idx < joy.buttonCount) ? (32 + idx) : -1;

            int ax0 = 0;
            int ax1 = 1;
            int ax2 = 2;
            int ax3 = 3;
            int ax4 = 4;
            int ax5 = 5;

            if (menuMap != null)
            {
                AddAxis(menuMap, ax0, "HorizontalMenu", false);
                AddAxis(menuMap, ax1, "VerticalMenu", true);
                // Cruceta (D-pad) en Unity Android: Axis 4 (X) y Axis 5 (Y invertido)
                if (joy.axisCount > 4) AddAxis(menuMap, ax4, "HorizontalMenu", false);
                if (joy.axisCount > 5) AddAxis(menuMap, ax5, "VerticalMenu", true);
                AddButton(menuMap, B(0), "Accept");
                AddButton(menuMap, B(1), "Cancel");
                // 1:1 con PC Start.unity: Y (B3) = GlyphMenu / ShopReroll, X (B2) = Exit Button Right (Teleport)
                AddButton(menuMap, B(3), "ShopReroll");
                AddButton(menuMap, B(3), "GlyphMenu");
                AddButton(menuMap, B(4), "TabLeft");
                AddButton(menuMap, B(5), "TabRight");
                AddButton(menuMap, B(3), "ShopTop");
                AddButton(menuMap, B(2), "ShopLeft");
                AddButton(menuMap, B(1), "ShopRight");
                AddButton(menuMap, B(0), "ShopBottom");
                AddButton(menuMap, B(4), "Exit Button Left");
                AddButton(menuMap, B(2), "Exit Button Right");
                AddButton(menuMap, B(11), "Select");
                AddButton(menuMap, B(6), "Select");
                AddButton(menuMap, B(8), "Select");
                AddButton(menuMap, B(10), "Pause");
                AddButton(menuMap, B(7), "Pause");
            }

            if (defMap != null)
            {
                AddAxis(defMap, ax0, "HorizontalMove", false);
                AddAxis(defMap, ax1, "VerticalMove", true);
                if (joy.axisCount > 4) AddAxis(defMap, ax4, "HorizontalMove", false);
                if (joy.axisCount > 5) AddAxis(defMap, ax5, "VerticalMove", true);
                if (joy.axisCount > 2) AddAxis(defMap, ax2, "HorizontalAim", false);
                if (joy.axisCount > 3) AddAxis(defMap, ax3, "VerticalAim", true);
                if (joy.axisCount > 2) AddAxis(defMap, ax2, "HorizontalRadial", false);
                if (joy.axisCount > 3) AddAxis(defMap, ax3, "VerticalRadial", true);
                AddButton(defMap, B(0), "BasicAttack");
                AddButton(defMap, B(4), "ControllerMobility");
                AddButton(defMap, B(1), "ControllerMobility");
                AddButton(defMap, B(5), "ControllerGlyph");
                AddButton(defMap, B(4), "Exit Button Left");
                AddButton(defMap, B(2), "Exit Button Right");
                AddButton(defMap, B(3), "ShopReroll");
                AddButton(defMap, B(11), "Select");
                AddButton(defMap, B(6), "Select");
                AddButton(defMap, B(8), "Select");
                AddButton(defMap, B(10), "Pause");
                AddButton(defMap, B(7), "Pause");
            }
        }
        else
        {
            // Si fue reconocido por Rewired pero con alwaysUseUnityInput=1 en Android, asegurar eje Y y D-pad en MenuCat
            if (menuMap != null && joy.axisCount > 5)
            {
                AddAxis(menuMap, 4, "HorizontalMenu", false);
                AddAxis(menuMap, 5, "VerticalMenu", true);
            }
            // Asegurar botón Select/Back/View/Share/Minus/Button 11/6 mapeado a "Select" en MenuCat y Default
            try
            {
                var btns = joy.ButtonElementIdentifiers;
                for (int bi = 0; bi < btns.Count; bi++)
                {
                    string bn = btns[bi].name ?? "";
                    if (bn.Equals("Back", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Select", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("View", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Share", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Minus", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Left Menu", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Button 11", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Button_11", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Button 6", System.StringComparison.OrdinalIgnoreCase) ||
                        bn.Equals("Button_6", System.StringComparison.OrdinalIgnoreCase))
                    {
                        int eid = btns[bi].id;
                        if (menuMap != null) AddButton(menuMap, eid, "Select");
                        if (defMap != null) AddButton(defMap, eid, "Select");
                    }
                }
            }
            catch {}
        }
    }
}

public static class AndroidPortBootstrap
{
    [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.BeforeSceneLoad)]
    private static void Init()
    {
        // CRÍTICO: forzar InvariantCulture antes de cargar escenas/datos.
        // En dispositivos Android en español (es-ES, separador decimal ','), float.Parse() en scr_RoomGenerator.cs
        // y scr_TutorialManager.cs interpreta "-0.1669655" como -1669655, destruyendo todas las salas de los Actos 1-6 y el tutorial!
        CultureInfo.DefaultThreadCurrentCulture = CultureInfo.InvariantCulture;
        CultureInfo.DefaultThreadCurrentUICulture = CultureInfo.InvariantCulture;
        Thread.CurrentThread.CurrentCulture = CultureInfo.InvariantCulture;
        Thread.CurrentThread.CurrentUICulture = CultureInfo.InvariantCulture;

        if (Application.platform != RuntimePlatform.Android) return;
        QualitySettings.vSyncCount = 0;
        Application.targetFrameRate = 60;
        Screen.sleepTimeout = SleepTimeout.NeverSleep;
        SceneManager.sceneLoaded += OnSceneLoaded;
        GameObject go = new GameObject("AndroidPortTicker");
        Object.DontDestroyOnLoad(go);
        go.AddComponent<AndroidPortTicker>();
        Application.backgroundLoadingPriority = UnityEngine.ThreadPriority.High;
        Debug.Log("[LOF-BOOT] Leap of Fate Android ready (" + Screen.width + "x" + Screen.height + ")");
    }

    private static void OnSceneLoaded(Scene scene, LoadSceneMode mode)
    {
        Thread.CurrentThread.CurrentCulture = CultureInfo.InvariantCulture;
        QualitySettings.vSyncCount = 0;
        if (Application.targetFrameRate < 60) Application.targetFrameRate = 60;
    }
}
EOF

# 5. Reconstruir todos los shaders dummy a CG/HLSL compatible con OpenGL ES 3 (idempotente)
python3 "$REPO_DIR/tools/fix_shaders.py" "$PROJ"

# 5b. Reparar fileIDs YAML duplicados generados por AssetRipper (sin esto Unity omite 9 prefabs críticos como Panel_Level y Panel_ControlsSettingsForController)
python3 "$REPO_DIR/tools/fix_duplicate_fileids.py" "$ASSETS"

# 5c. Resolver colisiones de nombres insensibles a mayúsculas en Linux (ej. RainDrop_01.mat vs Raindrop_01.mat)
#     Unity AssetDatabase es case-insensitive y descarta silenciosamente los archivos en colisión (-> material NULL magenta).
python3 - "$ASSETS" <<'PYEOF'
import os, sys
from collections import defaultdict

assets = sys.argv[1]
by_lower = defaultdict(list)
for dirpath, _, filenames in os.walk(assets):
    for f in sorted(filenames):
        if f.endswith(".meta"):
            continue
        full = os.path.join(dirpath, f)
        by_lower[full.lower()].append(full)

renamed = 0
for low, paths in sorted(by_lower.items()):
    if len(paths) <= 1:
        continue
    # Mantener el primero (orden lexicográfico estable) y renombrar los restantes preservando su .meta (GUID intacto)
    for idx, p in enumerate(paths[1:], start=1):
        base, ext = os.path.splitext(p)
        new_p = f"{base}__casefix{idx}{ext}"
        if not os.path.exists(new_p):
            os.rename(p, new_p)
            if os.path.exists(p + ".meta"):
                os.rename(p + ".meta", new_p + ".meta")
            print(f"  [CASEFIX] {os.path.relpath(p, assets)} -> {os.path.relpath(new_p, assets)}")
            renamed += 1
if renamed:
    print(f"  [CASEFIX] Resueltas {renamed} colisiones case-insensitive")
PYEOF

# 5d. Fijar alphaIsTransparency: 0 en texturas Premultiplied Alpha (atl_Vignet, atl_BlackScreen, atl_TitleScreen_V3)
#     Evita que Unity 2021 dilate RGB rojo de Vigneting_*_Hit sobre los píxeles alpha=0 de Vigneting_* (bordes rojos en todo el juego).
python3 - "$ASSETS" <<'PYEOF'
import os, sys, glob, re

assets = sys.argv[1]
pma_shader_guids = set()
for sf in glob.glob(os.path.join(assets, "**", "*.shader"), recursive=True):
    t = open(sf, "r", encoding="utf-8", errors="ignore").read()
    m = re.search(r'Shader\s+"([^"]+)"', t)
    if m and "premultipl" in m.group(1).lower():
        mf = sf + ".meta"
        if os.path.exists(mf):
            gm = re.search(r'^guid:\s*([0-9a-f]+)', open(mf).read(), re.M)
            if gm:
                pma_shader_guids.add(gm.group(1))

pma_tex_guids = set()
for mf in glob.glob(os.path.join(assets, "**", "*.mat"), recursive=True):
    t = open(mf, "r", encoding="utf-8", errors="ignore").read()
    sm = re.search(r'm_Shader:.*guid:\s*([0-9a-f]+)', t)
    if sm and sm.group(1) in pma_shader_guids:
        for tg in re.findall(r'm_Texture:.*guid:\s*([0-9a-f]+)', t):
            pma_tex_guids.add(tg)

fixed = 0
for tm in glob.glob(os.path.join(assets, "**", "*.png.meta"), recursive=True):
    t = open(tm, "r", encoding="utf-8", errors="ignore").read()
    gm = re.search(r'^guid:\s*([0-9a-f]+)', t, re.M)
    if gm and gm.group(1) in pma_tex_guids and "alphaIsTransparency: 1" in t:
        t = t.replace("alphaIsTransparency: 1", "alphaIsTransparency: 0")
        open(tm, "w", encoding="utf-8").write(t)
        print(f"  [PMA] alphaIsTransparency=0 en {os.path.relpath(tm, assets)}")
        fixed += 1
if fixed:
    print(f"  [PMA] Corregidas {fixed} texturas Premultiplied Alpha")
PYEOF

# 6. Limpiar ETC1_EXTERNAL_ALPHA de materiales sin _AlphaTex si existiera
python3 - "$ASSETS" <<'PYEOF'
import os, sys, glob
mats = glob.glob(os.path.join(sys.argv[1], "Material", "*.mat"))
fixed = 0
for m in mats:
    t = open(m, "r", encoding="utf-8", errors="ignore").read()
    if "ETC1_EXTERNAL_ALPHA" in t and "_AlphaTex" not in t:
        t = t.replace("ETC1_EXTERNAL_ALPHA", "")
        open(m, "w", encoding="utf-8").write(t)
        fixed += 1
if fixed:
    print(f"  [MAT] Limpiado ETC1_EXTERNAL_ALPHA en {fixed} materiales")
PYEOF

# 7. Polish visual 1:1 PC (Lightmapping Realtime + ContrastEnhance) + Icono + Filtros/Colores + Háptica + Trucos + Menú nativo + Créditos
mkdir -p "$ASSETS/Resources" "$ASSETS/AppIcon" "$ASSETS/Editor"
for pair in \
  "$REPO_DIR/tools/LoFPortPostFX.shader:$ASSETS/Resources/LoFPortPostFX.shader" \
  "$REPO_DIR/tools/LoFPortExtras.cs:$ASSETS/Scripts/Assembly-CSharp/LoFPortExtras.cs" \
  "$REPO_DIR/tools/LoFTouchGamepad.cs:$ASSETS/Scripts/Assembly-CSharp/LoFTouchGamepad.cs" \
  "$REPO_DIR/tools/app_icon.png:$ASSETS/AppIcon/app_icon.png" \
  "$REPO_DIR/tools/BuildAndroid.cs:$ASSETS/Editor/BuildAndroid.cs"; do
  src="${pair%%:*}"
  dst="${pair#*:}"
  if [ -f "$src" ]; then
    if [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; then
      cp "$src" "$dst"
      echo "  [EXTRAS] Copiado $(basename "$dst")"
    fi
  fi
done

python3 - "$ASSETS" <<'PYEOF'
import os, sys, glob, re

assets = sys.argv[1]

def write_if_changed(path, content):
    if os.path.exists(path):
        try:
            if open(path, "r", encoding="utf-8", errors="ignore").read() == content:
                return False
        except Exception:
            pass
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
    return True

# 7a. CRÍTICO (Unity 5.3 -> 2021): El juego PC NO usa lightmaps bakeados (0 lightmaps en level0..7),
#     pero 39 luces en escenas/prefabs tienen m_Lightmapping: 1 (Mixed) y las escenas enlazan LightingData.asset
#     de Unity 5.3, haciendo que Unity 2021 marque esas luces como isBaked=True (lightmapBakeType=2) y las APAGUE
#     en tiempo real (causa directa del Lobby oscuro en cmp_3 y del callejón oscuro en cmp_4).
lm_fixed = 0
ld_fixed = 0
for pattern in ("**/*.unity", "**/*.prefab"):
    for fp in glob.glob(os.path.join(assets, pattern), recursive=True):
        t = open(fp, "r", encoding="utf-8", errors="ignore").read()
        orig = t
        if "m_Lightmapping: 1" in t or "m_Lightmapping: 2" in t:
            t = re.sub(r"m_Lightmapping: [12]\b", "m_Lightmapping: 4", t)
            lm_fixed += 1
        if fp.endswith(".unity") and "m_LightingDataAsset:" in t and "{fileID: 0}" not in re.search(r"m_LightingDataAsset:[^\n]*", t).group(0):
            t = re.sub(r"m_LightingDataAsset: \{fileID: \d+, guid: [0-9a-f]+, type: \d+\}", "m_LightingDataAsset: {fileID: 0}", t)
            ld_fixed += 1
        if t != orig:
            write_if_changed(fp, t)
print(f"  [LIGHTMAP] Luces a Realtime (m_Lightmapping:4) en {lm_fixed} archivos; LightingDataAsset limpiado en {ld_fixed} escenas")

# 7a2. Tutorial_PC: desactivar sombras proyectadas de la Directional Light 108 &4191 (los edificios altos de fondo
#      proyectaban sombras duras con huecos de ventanas sobre las azoteas y bloques sólidos del tutorial).
tuto_scene = os.path.join(assets, "Scene/Tutorial_PC.unity")
if os.path.exists(tuto_scene):
    t = open(tuto_scene, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    m = re.search(r"(--- !u!108 &4191\n.*?m_Shadows:\n\s+m_Type: )1\b", t, re.S)
    if m:
        t = t[:m.start()] + m.group(1) + "0" + t[m.end():]
        write_if_changed(tuto_scene, t)
        print("  [SHADOWS] Tutorial_PC Directional Light 108 &4191 -> m_Shadows.m_Type=0")

# 7b. Reactivar ContrastEnhance en Android (scr_CameraScript.cs y scr_IntroCameraScript.cs) para paridad 1:1 PC
cam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_CameraScript.cs")
if os.path.exists(cam_cs):
    t = open(cam_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = t.replace(
        "if (contrastEnhance != null) contrastEnhance.enabled = false;",
        "if (contrastEnhance != null) contrastEnhance.enabled = option.contrastEnhance && postEffectQuality > 0;"
    )
    if t != orig:
        write_if_changed(cam_cs, t)
        print("  [POSTFX] ContrastEnhance reactivado en scr_CameraScript.cs")

icam_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_IntroCameraScript.cs")
if os.path.exists(icam_cs):
    t = open(icam_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = t.replace(
        "\t\t\tif (contrastEnhance != null) contrastEnhance.enabled = false;\n",
        "\t\t\t// Mantener contrastEnhance activo en intro como en PC\n"
    )
    if t != orig:
        write_if_changed(icam_cs, t)
        print("  [POSTFX] ContrastEnhance reactivado en scr_IntroCameraScript.cs")

# 7c. scr_Avatar.cs -> Trucos (Invulnerable, Usos infinitos) + Háptica (disparar, teletransportar, recibir daño)
av_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Avatar.cs")
if os.path.exists(av_cs):
    t = open(av_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_AVATAR_HOOKS_V1" not in t:
        t = t.replace(
            "\t\tif (scr_DevManager.Instance.opMode)\n\t\t{\n\t\t\treturn true;\n\t\t}",
            "\t\t/* LOF_PORT_AVATAR_HOOKS_V1 */\n\t\tif (scr_DevManager.Instance.opMode || LoFPortExtras.CheatInvulnerable)\n\t\t{\n\t\t\treturn true;\n\t\t}",
            1
        )
        t = t.replace(
            "\t\t\tonAvatarDamaged();",
            "\t\t\tonAvatarDamaged();\n\t\t\tLoFPortExtras.VibrateDamage();",
            1
        )
        t = t.replace(
            "return !scr_DevManager.Instance.cheatModeAvatar && !infiniteCharge && !scr_DevManager.Instance.debugDontUseCharge && IsInCombat();",
            "return !scr_DevManager.Instance.cheatModeAvatar && !infiniteCharge && !LoFPortExtras.CheatInfiniteUses && !scr_DevManager.Instance.debugDontUseCharge && IsInCombat();",
            1
        )
        t = t.replace(
            "\tpublic virtual void FireBasicAttack()\n\t{",
            "\tpublic virtual void FireBasicAttack()\n\t{\n\t\tLoFPortExtras.VibrateShoot();",
            1
        )
        t = t.replace(
            "\tpublic virtual void OnRelicShot()\n\t{",
            "\tpublic virtual void OnRelicShot()\n\t{\n\t\tLoFPortExtras.VibrateShoot();",
            1
        )
        t = t.replace(
            "\tpublic virtual void StartShadowWalk()\n\t{",
            "\tpublic virtual void StartShadowWalk()\n\t{\n\t\tLoFPortExtras.VibrateTeleport();",
            1
        )
        t = t.replace(
            "\tpublic void EnterTeleport()\n\t{",
            "\tpublic void EnterTeleport()\n\t{\n\t\tLoFPortExtras.VibrateTeleport();",
            1
        )
    if t != orig:
        write_if_changed(av_cs, t)
        print("  [EXTRAS] Hooks de háptica y trucos aplicados en scr_Avatar.cs")

# 7d. scr_GameManager.cs -> Cargar preferencias port + reaplicar Desbloquear Todo si está activo
gm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_GameManager.cs")
if os.path.exists(gm_cs):
    t = open(gm_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_GM_UNLOCK_V1" not in t:
        t = t.replace(
            "\tpublic void InitializeUnlocked()\n\t{",
            "\tpublic void InitializeUnlocked()\n\t{\n\t\t/* LOF_PORT_GM_UNLOCK_V1 */\n\t\tLoFPortExtras.EnsureLoaded();",
            1
        )
        t = t.replace(
            "\t\t\tscr_Player.Instance.ProcessCompletedMissionRewards();\n\t\t}",
            "\t\t\tscr_Player.Instance.ProcessCompletedMissionRewards();\n\t\t}\n\t\tLoFPortExtras.ApplyUnlockAll(false);",
            1
        )
    if t != orig:
        write_if_changed(gm_cs, t)
        print("  [EXTRAS] Hook InitializeUnlocked aplicado en scr_GameManager.cs")

# 7e. scr_PanelVolumes.cs -> Inyectar entradas limpias en Panel_Options + abrir siempre ControlsSettingsForController
pv_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PanelVolumes.cs")
if os.path.exists(pv_cs):
    t = open(pv_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_OPTIONS_HOOK_V1" not in t:
        t = t.replace(
            "\t\tStartCoroutine(Load());",
            "\t\t/* LOF_PORT_OPTIONS_HOOK_V1 */\n\t\tLoFPortExtras.InjectOptionsUI(this);\n\t\tStartCoroutine(Load());",
            1
        )
    if "LOF_ANDROID_ONLY_GAMEPAD_CTRL_V1" not in t:
        t = t.replace(
            'string targetPanel = useCtrl ? "ControlsSettingsForController" : "ControlsSettings";',
            '/* LOF_ANDROID_ONLY_GAMEPAD_CTRL_V1 */ string targetPanel = (Application.platform == RuntimePlatform.Android || useCtrl) ? "ControlsSettingsForController" : "ControlsSettings";',
            1
        )
    if t != orig:
        write_if_changed(pv_cs, t)
        print("  [EXTRAS] Hooks Panel_Options + Gamepad-only Controls aplicados en scr_PanelVolumes.cs")

# 7f. scr_PanelCredits.cs -> Añadir "Ported by Juanmote" al final de los créditos
pc_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PanelCredits.cs")
if os.path.exists(pc_cs):
    t = open(pc_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_CREDITS_HOOK_V1" not in t:
        t = t.replace(
            "\t\ttable.Reposition();",
            "\t\t/* LOF_PORT_CREDITS_HOOK_V1 */\n\t\tLoFPortExtras.InjectCredits(this);\n\t\ttable.Reposition();",
            1
        )
    if t != orig:
        write_if_changed(pc_cs, t)
        print("  [EXTRAS] Hook Créditos aplicado en scr_PanelCredits.cs")

# 8a. Fix SkinButton (7) en Panel_CharacterSelection.prefab (GO=990000001 tenía obj:{fileID: 195478} por duplicado de AssetRipper)
#     + fallback en scr_CharacterSelection_Skins.cs usando UIButton.current.gameObject
cs_prefab = os.path.join(assets, "Resources/panels/Panel_CharacterSelection.prefab")
if os.path.exists(cs_prefab):
    t = open(cs_prefab, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    # Solo dentro del componente UIButton &11489580 de SkinButton (7)
    m = re.search(r"(--- !u!114 &11489580\n.*?m_GameObject: \{fileID: 990000001\}.*?mMethodName: SetSpecificColor\n\s+mParameters:\n\s+- obj: \{fileID: )195478(\})", t, re.S)
    if m:
        t = t[:m.start()] + m.group(1) + "990000001" + m.group(2) + t[m.end():]
        write_if_changed(cs_prefab, t)
        print("  [SKINFIX] SkinButton (7) onClick parameter corregido a fileID 990000001")

sk_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_CharacterSelection_Skins.cs")
if os.path.exists(sk_cs):
    t = open(sk_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_SKIN7_FIX_V1" not in t:
        t = t.replace(
            "\tpublic void SetSpecificColor(GameObject sender)\n\t{\n\t\tif (scr_PanelManager.Instance.LockButtons())\n\t\t{",
            "\tpublic void SetSpecificColor(GameObject sender)\n\t{\n\t\t/* LOF_SKIN7_FIX_V1 */\n\t\tif ((sender == null || !sender.name.StartsWith(\"SkinButton\")) && UIButton.current != null)\n\t\t{\n\t\t\tsender = UIButton.current.gameObject;\n\t\t}\n\t\tif (scr_PanelManager.Instance.LockButtons())\n\t\t{",
            1
        )
    if t != orig:
        write_if_changed(sk_cs, t)
        print("  [SKINFIX] Fallback UIButton.current aplicado en scr_CharacterSelection_Skins.cs")

# 8b. Panel_VideoSettings -> Inyectar FILTRO y COLOR dentro de Opciones de Vídeo
vid_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PanelVideoSettings.cs")
if os.path.exists(vid_cs):
    t = open(vid_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_VIDEO_HOOK_V1" not in t:
        t = t.replace(
            "\tprivate void OnEnable()\n\t{\n\t\tStartCoroutine(Init());",
            "\tprivate void OnEnable()\n\t{\n\t\t/* LOF_PORT_VIDEO_HOOK_V1 */\n\t\tLoFPortExtras.InjectVideoUI(this);\n\t\tStartCoroutine(Init());",
            1
        )
    if t != orig:
        write_if_changed(vid_cs, t)
        print("  [EXTRAS] Hook Filtro/Color aplicado en scr_PanelVideoSettings.cs")

# 8c. ControllerInputAssignementManager -> Inyectar Vibración + Gamepad táctil y ocultar teclado/ratón
ctrl_cs = os.path.join(assets, "Scripts/Assembly-CSharp/ControllerInputAssignementManager.cs")
if os.path.exists(ctrl_cs):
    t = open(ctrl_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_PORT_CTRL_HOOK_V1" not in t:
        t = t.replace(
            "\t\tActiveJoystickID = scr_UserInput.Instance.CurrentJoystickID;\n\t}",
            "\t\tActiveJoystickID = scr_UserInput.Instance.CurrentJoystickID;\n\t\t/* LOF_PORT_CTRL_HOOK_V1 */\n\t\tLoFPortExtras.InjectControlsUI(this);\n\t}",
            1
        )
        t = t.replace(
            "if (!_defaultConfirmationOpen && !IsAnyInputOnAssignement() && (Input.GetKeyDown(KeyCode.Escape) || (player != null && player.GetButtonDown(\"Cancel\"))))",
            "LoFPortControlsInjector _ci = GetComponent<LoFPortControlsInjector>();\n\t\t\tif ((_ci == null || !_ci.IsSubMenuOpen) && !_defaultConfirmationOpen && !IsAnyInputOnAssignement() && (Input.GetKeyDown(KeyCode.Escape) || (player != null && LoFTouchGamepad.GetButtonDown(player, \"Cancel\"))))",
            1
        )
    if t != orig:
        write_if_changed(ctrl_cs, t)
        print("  [EXTRAS] Hook Controles (Vibración + Gamepad táctil + sin teclado) aplicado en ControllerInputAssignementManager.cs")

# 8d. scr_UserInput.cs -> Solo Gamepad en Android (deshabilitar teclado y ratón)
ui_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_UserInput.cs")
if os.path.exists(ui_cs):
    t = open(ui_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_GAMEPAD_ONLY_V1" not in t:
        t = re.sub(
            r"if \(Application\.platform == RuntimePlatform\.Android\)\s*\{\s*Player p0 = ReInput\.players\.GetPlayer\(0\);.*?\n\t\t\}",
            "/* LOF_GAMEPAD_ONLY_V1 */\n\t\tif (Application.platform == RuntimePlatform.Android)\n\t\t{\n\t\t\tpcControls = true;\n\t\t\tusingController = true;\n\t\t}",
            t,
            count=1,
            flags=re.S
        )
        t = t.replace(
            "\tpublic void MoveCharacterByKeyBoard()\n\t{",
            "\tpublic void MoveCharacterByKeyBoard()\n\t{\n\t\tif (Application.platform == RuntimePlatform.Android) return;",
            1
        )
        t = t.replace(
            "\tprivate void ProcessKeyboardAndMouse()\n\t{",
            "\tprivate void ProcessKeyboardAndMouse()\n\t{\n\t\tif (Application.platform == RuntimePlatform.Android) return;",
            1
        )
        t = t.replace(
            "usingController = hasPad;",
            "usingController = true;",
            1
        )
    if t != orig:
        write_if_changed(ui_cs, t)
        print("  [INPUT] Modo Solo Gamepad (sin teclado/ratón) aplicado en scr_UserInput.cs")

# 8e. Puente Rewired -> LoFTouchGamepad en todos los scripts que leen Rewired Player
rewired_files = [
    "scr_UserInput.cs", "UICamera.cs", "scr_UIKeyRewired.cs", "scr_UIKeyBindingRewired.cs",
    "scr_ExitButton.cs", "scr_AltarButton.cs", "scr_Panel_CharacterSelection.cs",
    "scr_LevelBar.cs", "scr_Level.cs", "scr_PanelCredits.cs", "scr_VideoManager.cs",
    "scr_Button_HelpMe_Card.cs", "scr_CardPowerButton.cs"
]
bridge_pat = re.compile(
    r"(?<!LoFTouchGamepad\.)"
    r"\b(player|p|_GamepadPlayer|ReInput\.players\.GetPlayer\(0\))"
    r"\.(GetAxis|GetAxisRaw|GetButton|GetButtonDown|GetButtonUp)\("
)
bridged = 0
for fn in rewired_files:
    fp = os.path.join(assets, "Scripts/Assembly-CSharp", fn)
    if not os.path.exists(fp):
        continue
    t = open(fp, "r", encoding="utf-8", errors="ignore").read()
    nt = bridge_pat.sub(r"LoFTouchGamepad.\2(\1, ", t)
    if nt != t:
        write_if_changed(fp, nt)
        bridged += 1
if bridged:
    print(f"  [TOUCHPAD] Puente Rewired -> LoFTouchGamepad aplicado en {bridged} scripts")

# ======================== SECCIÓN 9 (v0.1.16): CORRECCIONES GRÁFICAS Y DE MENÚ SISTÉMICAS ========================

# 9a. Normal maps reales (*_NRM*.png) tenían textureType: 8 y sRGBTexture: 1 -> UnpackNormal en GLES3
#     hacía R*A=0.25 inclinando normales 30° en suelos de Niveles 1, 3, 4 e Ice, y en Nivel 2 A=255 rompía especular/bloom.
nrm_fixed = 0
for nrm_name in (
    "Ice_Floor_NRM.png.meta",
    "Tex_Ground_LVL4_Woodenfloor_NRM.png.meta",
    "Tex_Lvl1GroundInner_NRM.png.meta",
    "Tex_Lvl2GroundInner_NRM.png.meta",
    "Tex_Lvl2GroundInner_NRM_0.png.meta",
    "Tex_Lvl3GroundInner_t_d_NRM.png.meta",
):
    for mp in glob.glob(os.path.join(assets, "**", nrm_name), recursive=True):
        t = open(mp, "r", encoding="utf-8", errors="ignore").read()
        orig = t
        t = re.sub(r"textureType:\s*8\b", "textureType: 1", t)
        t = re.sub(r"sRGBTexture:\s*1\b", "sRGBTexture: 0", t)
        if t != orig:
            write_if_changed(mp, t)
            nrm_fixed += 1
if nrm_fixed:
    print(f"  [NORMALMAP] Convertidos {nrm_fixed} normal maps a textureType:1 / sRGB:0")

# 9a2. Mat_Lvl2GroundInner_t_d.mat: único suelo sin textura _Spec (default white) y _SpecularTint=(0.5,0.5,0.5)
#      que disparaba Bloom verde nuclear en combate; alinear con Mat_Lvl3GroundInner_t_D (_SpecularTint=0, _SelfIllum=0.06).
for m2 in glob.glob(os.path.join(assets, "**", "Mat_Lvl2GroundInner_t_d.mat"), recursive=True):
    t = open(m2, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = re.sub(
        r"(name: _SpecularTint\n\s+second: )\{r: [0-9.\-]+, g: [0-9.\-]+, b: [0-9.\-]+, a: [0-9.\-]+\}",
        r"\1{r: 0, g: 0, b: 0, a: 0.5}",
        t,
    )
    t = re.sub(
        r"(name: _SelfIllumStrength\n\s+second: )0\.18\b",
        r"\g<1>0.06",
        t,
    )
    if t != orig:
        write_if_changed(m2, t)
        print("  [MAT-LVL2] Mat_Lvl2GroundInner_t_d ajustado (_SpecularTint=0, _SelfIllumStrength=0.06)")

# 9b. Eliminar raya recta de sombra en el suelo (cascade split en 10m): shadowCascades: 0, shadowDistance: 70
#     en ProjectSettings/QualitySettings.asset + light.shadowNormalBias = 0.05f en scr_RoomGenerator.cs
qs_path = os.path.join(os.path.dirname(assets), "ProjectSettings", "QualitySettings.asset")
if os.path.exists(qs_path):
    t = open(qs_path, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    t = re.sub(r"shadowCascades:\s*4\b", "shadowCascades: 0", t)
    t = re.sub(r"shadowDistance:\s*150\b", "shadowDistance: 70", t)
    if t != orig:
        write_if_changed(qs_path, t)
        print("  [SHADOWS] QualitySettings.asset: shadowCascades=0, shadowDistance=70 (sin línea de corte en el suelo)")

rg_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_RoomGenerator.cs")
if os.path.exists(rg_cs):
    t = open(rg_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_SHADOW_NORMAL_BIAS_V1" not in t:
        t = t.replace(
            "light.shadowBias = float.Parse(list[14]);",
            "light.shadowBias = float.Parse(list[14]);\n\t\t\t\t\tlight.shadowNormalBias = 0.05f; /* LOF_SHADOW_NORMAL_BIAS_V1 */",
            1,
        )
    if t != orig:
        write_if_changed(rg_cs, t)
        print("  [SHADOWS] shadowNormalBias=0.05f aplicado en scr_RoomGenerator.cs")

# 9c. Glitch gráfico de líneas negras en selección de aspectos de Aeon:
#     Avatar_trenchcoat_mesh (137 &13760441) tenía bone[30]={fileID: 415106} (selectedIcon UI) en vez de Avatarbelt_B3 (990000002).
if os.path.exists(cs_prefab):
    t = open(cs_prefab, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    idx = t.find("--- !u!137 &13760441")
    if idx != -1:
        end_idx = t.find("--- !u!", idx + 10)
        blk = t[idx:end_idx] if end_idx != -1 else t[idx:]
        if "- {fileID: 415106}" in blk:
            blk_new = blk.replace("- {fileID: 415106}", "- {fileID: 990000002}")
            t = t[:idx] + blk_new + (t[end_idx:] if end_idx != -1 else "")
            write_if_changed(cs_prefab, t)
            print("  [AEON-MESH] Bone[30] de Avatar_trenchcoat_mesh corregido (415106 -> 990000002 Avatarbelt_B3)")

# 9d. Cartas blancas sin borde en Niveles 4/6 y 5/6: Background_lvl4__casefix1 y Background_lvl5__casefix1
#     no coincidían con GetTexture("Background_lvl4", ...). Tolerar sufijo __casefix en scr_Card.cs y PlayIdleAnimations.cs.
card_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Card.cs")
if os.path.exists(card_cs):
    t = open(card_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_CASEFIX_CARD_TEX_V1" not in t:
        old_gt = """\tprivate Texture GetTexture(string frontTex, List<Texture> list)
\t{
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i].name == frontTex)
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\treturn null;
\t}"""
        new_gt = """\tprivate Texture GetTexture(string frontTex, List<Texture> list)
\t{
\t\t/* LOF_CASEFIX_CARD_TEX_V1 */
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i] != null && list[i].name == frontTex)
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\tstring cfPrefix = frontTex + "__casefix";
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i] != null && list[i].name.StartsWith(cfPrefix, System.StringComparison.OrdinalIgnoreCase))
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\treturn null;
\t}"""
        if old_gt in t:
            t = t.replace(old_gt, new_gt, 1)
    if t != orig:
        write_if_changed(card_cs, t)
        print("  [CARDS] GetTexture tolerante a __casefix aplicado en scr_Card.cs (bordes Lvl 4 y Lvl 5)")

pia_cs = os.path.join(assets, "Scripts/Assembly-CSharp/PlayIdleAnimations.cs")
if os.path.exists(pia_cs):
    t = open(pia_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_CASEFIX_IDLE_V1" not in t:
        t = t.replace(
            'if (item.clip.name == "idle")',
            'if (item.clip.name == "idle" || item.clip.name.StartsWith("idle__casefix")) /* LOF_CASEFIX_IDLE_V1 */',
            1,
        )
    if t != orig:
        write_if_changed(pia_cs, t)

# 9e. Parpadeo de la barra dorada al hablar con el jefe (Z-fighting en Cinematic Bar.prefab y Chest Bar.prefab:
#     separación world Z era 0.000857 unidades). Aumentar separación local Z y asignar m_CustomRenderQueue.
for bar_name in ("Cinematic Bar.prefab", "Chest Bar.prefab"):
    for bp in glob.glob(os.path.join(assets, "**", bar_name), recursive=True):
        t = open(bp, "r", encoding="utf-8", errors="ignore").read()
        orig = t
        t = t.replace("m_LocalPosition: {x: 0, y: -0, z: 0.02}", "m_LocalPosition: {x: 0, y: -0, z: -0.5}")
        t = t.replace("m_LocalPosition: {x: 0.1, y: 0, z: 0.10000001}", "m_LocalPosition: {x: 0.1, y: 0, z: 0.6}")
        if t != orig:
            write_if_changed(bp, t)
            print(f"  [BAR-ZFIGHT] Separación Z corregida en {bar_name}")

for mat_name, rq in (
    ("Mat_Chest_LifeBarBackground.mat", 2000),
    ("Mat_Chest_LifeBarBar.mat", 2001),
    ("Mat_Chest_LifeBarFront.mat", 3000),
):
    for mp in glob.glob(os.path.join(assets, "**", mat_name), recursive=True):
        t = open(mp, "r", encoding="utf-8", errors="ignore").read()
        orig = t
        t = re.sub(r"m_CustomRenderQueue:\s*-?\d+", f"m_CustomRenderQueue: {rq}", t)
        if t != orig:
            write_if_changed(mp, t)
            print(f"  [BAR-ZFIGHT] {mat_name} -> m_CustomRenderQueue={rq}")

# 9f. Menú Controles: "TELETRANSPORTAR" se comía la caja "Button 3" por mOverflow: 1 (ResizeFreely) en Teleport/Header (114 &11404232)
ctrl_prefab = os.path.join(assets, "Resources/panels/Panel_ControlsSettingsForController.prefab")
if os.path.exists(ctrl_prefab):
    t = open(ctrl_prefab, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    for fid, new_w in (("11404232", 325), ("11414066", 280), ("11410871", 280)):
        idx = t.find(f"--- !u!114 &{fid}")
        if idx != -1:
            end_idx = t.find("--- !u!", idx + 10)
            blk = t[idx:end_idx] if end_idx != -1 else t[idx:]
            blk2 = re.sub(r"mWidth:\s*\d+", f"mWidth: {new_w}", blk, count=1)
            blk2 = re.sub(r"mOverflow:\s*1\b", "mOverflow: 0", blk2, count=1)
            if blk2 != blk:
                t = t[:idx] + blk2 + (t[end_idx:] if end_idx != -1 else "")
    if t != orig:
        write_if_changed(ctrl_prefab, t)
        print("  [CTRL-UI] TELETRANSPORTAR y etiquetas de Teleport ajustadas (ShrinkContent sin solape con Button 3)")

# 9g. Truco "Recursos infinitos" en scr_ResourceManager.cs y Karma.cs (llaves, maná, poderes, karma, almas de Rasimov)
rm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_ResourceManager.cs")
if os.path.exists(rm_cs):
    t = open(rm_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_CHEAT_INF_RES_V1" not in t:
        t = t.replace(
            "\tpublic int GetResource(resourceType type)\n\t{\n\t\tswitch (type)",
            """\tpublic int GetResource(resourceType type)
\t{
\t\t/* LOF_CHEAT_INF_RES_V1 */
\t\tif (LoFPortExtras.CheatInfiniteResources)
\t\t{
\t\t\tif (type == resourceType.Key || type == resourceType.Power) return 99;
\t\t\tif (type == resourceType.Mana || type == resourceType.Karma || type == resourceType.LifeEssence) return 9999;
\t\t}
\t\tswitch (type)""",
            1,
        )
        t = t.replace(
            "\tpublic void SetResourceChanges(resourceType type, int amount, [Optional] Vector2 screenPos, bool fromShop = false)\n\t{",
            """\tpublic void SetResourceChanges(resourceType type, int amount, [Optional] Vector2 screenPos, bool fromShop = false)
\t{
\t\tif (LoFPortExtras.CheatInfiniteResources && amount < 0 && (type == resourceType.Key || type == resourceType.Power || type == resourceType.Mana || type == resourceType.Karma || type == resourceType.LifeEssence))
\t\t{
\t\t\treturn;
\t\t}""",
            1,
        )
    if t != orig:
        write_if_changed(rm_cs, t)
        print("  [CHEATS] Recursos infinitos aplicado en scr_ResourceManager.cs")

karma_cs = os.path.join(assets, "Scripts/Assembly-CSharp/Karma.cs")
if os.path.exists(karma_cs):
    t = open(karma_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_CHEAT_INF_KARMA_V1" not in t:
        t = t.replace(
            "\tpublic int karma { get; private set; }",
            "\tprivate int _karmaVal;\n\tpublic int karma { get { return LoFPortExtras.CheatInfiniteResources ? 9999 : _karmaVal; } private set { _karmaVal = value; } }",
            1,
        )
        t = t.replace(
            '\t\t\tjSONObject.Add("Karma", karma);',
            '\t\t\tjSONObject.Add("Karma", _karmaVal);',
            1,
        )
        t = t.replace(
            "\tpublic bool BuyInShop(int price)\n\t{",
            "\tpublic bool BuyInShop(int price)\n\t{\n\t\t/* LOF_CHEAT_INF_KARMA_V1 */\n\t\tif (LoFPortExtras.CheatInfiniteResources && price > 0) return true;",
            1,
        )
        t = t.replace(
            "\tpublic bool CanRestartRoom()\n\t{\n\t\treturn karma >= restartRoomCost;\n\t}",
            "\tpublic bool CanRestartRoom()\n\t{\n\t\tif (LoFPortExtras.CheatInfiniteResources) return true;\n\t\treturn karma >= restartRoomCost;\n\t}",
            1,
        )
        t = t.replace(
            "\tpublic bool PayForRestartRoom()\n\t{",
            "\tpublic bool PayForRestartRoom()\n\t{\n\t\tif (LoFPortExtras.CheatInfiniteResources) return true;",
            1,
        )
        t = t.replace(
            "\tpublic void SetKarmaChange(int amount, bool useFloating = true)\n\t{",
            "\tpublic void SetKarmaChange(int amount, bool useFloating = true)\n\t{\n\t\tif (LoFPortExtras.CheatInfiniteResources && amount < 0) return;",
            1,
        )
        t = t.replace(
            "\t\tkarma += amount;",
            "\t\t_karmaVal += amount;",
            1,
        )
        t = t.replace(
            "\tpublic int GetKarmaCostForCharacter(CharacterEnum currCharacter)\n\t{",
            "\tpublic int GetKarmaCostForCharacter(CharacterEnum currCharacter)\n\t{\n\t\tif (LoFPortExtras.CheatInfiniteResources) return 0;",
            1,
        )
    if t != orig:
        write_if_changed(karma_cs, t)
        print("  [CHEATS] Recursos infinitos (Karma) aplicado en Karma.cs")

# 9h. scr_UserInput.cs -> Null-guard en AimWithController() para evitar NRE en frame 1 de Start sin avatar
if os.path.exists(ui_cs):
    t = open(ui_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_AIM_NULLGUARD_V1" not in t:
        t = t.replace(
            "\tprivate void AimWithController()\n\t{\n\t\tbool flag = UseFreeCursor();\n\t\tbool bulletTime = scr_GOList.Instance.GetCurrentAvatarScript().GetBulletTime();",
            """\tprivate void AimWithController()
\t{
\t\t/* LOF_AIM_NULLGUARD_V1 */
\t\tif (scr_GOList.Instance == null || scr_GOList.Instance.GetCurrentAvatarScript() == null) return;
\t\tbool flag = UseFreeCursor();
\t\tbool bulletTime = scr_GOList.Instance.GetCurrentAvatarScript().GetBulletTime();""",
            1,
        )
    if t != orig:
        write_if_changed(ui_cs, t)
        print("  [INPUT] Null-guard en AimWithController aplicado en scr_UserInput.cs")

# ======================== SECCIÓN 10 (v0.1.17): BARAJA LVL5, SELECT DIFICULTAD, FPS TELETRANSPORTE/DASH ========================

# 10a. scr_Shuffler.cs -> GetTexture tolerante a sufijo __casefix (bordes blancos al desplegar baraja en Nivel 5/6)
shuf_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Shuffler.cs")
if os.path.exists(shuf_cs):
    t = open(shuf_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_CASEFIX_SHUFFLER_TEX_V1" not in t:
        old_sgt = """\tprivate Texture GetTexture(string frontTex, List<Texture> list)
\t{
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i].name == frontTex)
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\treturn null;
\t}"""
        new_sgt = """\tprivate Texture GetTexture(string frontTex, List<Texture> list)
\t{
\t\t/* LOF_CASEFIX_SHUFFLER_TEX_V1 */
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i] != null && list[i].name == frontTex)
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\tstring cfPrefix = frontTex + "__casefix";
\t\tfor (int i = 0; i < list.Count; i++)
\t\t{
\t\t\tif (list[i] != null && list[i].name.StartsWith(cfPrefix, System.StringComparison.OrdinalIgnoreCase))
\t\t\t{
\t\t\t\treturn list[i];
\t\t\t}
\t\t}
\t\treturn null;
\t}"""
        if old_sgt in t:
            t = t.replace(old_sgt, new_sgt, 1)
    if t != orig:
        write_if_changed(shuf_cs, t)
        print("  [CARDS] GetTexture tolerante a __casefix aplicado en scr_Shuffler.cs (baraja Lvl 4/5)")

# 10b. scr_CameraScript.cs -> No reactivar motionBlur.enabled=true en StartShadowWalk() en Android (bajón de FPS a 53 en dash)
if os.path.exists(cam_cs):
    t = open(cam_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_NO_SHADOWWALK_MBLUR_V1" not in t:
        old_sw = "\tpublic void StartShadowWalk()\n\t{\n\t\tif (!scr_PerformanceManager.instance.BehaveLikeIOS && !noPostEffect && useMotionBlurOnShadowWalk && scr_PerformanceManager.instance.GetPostEffectQuality() > 1)"
        new_sw = "\tpublic void StartShadowWalk()\n\t{\n\t\t/* LOF_ANDROID_NO_SHADOWWALK_MBLUR_V1 */\n\t\tif (Application.platform == RuntimePlatform.Android) return;\n\t\tif (!scr_PerformanceManager.instance.BehaveLikeIOS && !noPostEffect && useMotionBlurOnShadowWalk && scr_PerformanceManager.instance.GetPostEffectQuality() > 1)"
        if old_sw in t:
            t = t.replace(old_sw, new_sw, 1)
    if t != orig:
        write_if_changed(cam_cs, t)
        print("  [FPS] MotionBlur bloqueado en StartShadowWalk() para Android")

# 10c. scr_Panel_CharacterSelection.cs -> Fallback físico para botón Select (JoystickButton11/6/12/8) al cambiar dificultad en Android
pcs_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Panel_CharacterSelection.cs")
if os.path.exists(pcs_cs):
    t = open(pcs_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_ANDROID_SELECT_DIFF_V2" not in t:
        new_sel = 'if (LoFTouchGamepad.GetButtonDown(player, "Select") || (Application.platform == RuntimePlatform.Android && (Input.GetKeyDown(KeyCode.JoystickButton11) || Input.GetKeyDown(KeyCode.JoystickButton6) || Input.GetKeyDown(KeyCode.JoystickButton12) || Input.GetKeyDown(KeyCode.JoystickButton8)))) /* LOF_ANDROID_SELECT_DIFF_V2 */'
        for pat in (
            'if (LoFTouchGamepad.GetButtonDown(player, "Select") || (Application.platform == RuntimePlatform.Android && (Input.GetKeyDown(KeyCode.JoystickButton6) || Input.GetKeyDown(KeyCode.JoystickButton8)))) /* LOF_ANDROID_SELECT_DIFF_V1 */',
            'if (LoFTouchGamepad.GetButtonDown(player, "Select"))',
            'if (player.GetButtonDown("Select"))',
        ):
            if pat in t:
                t = t.replace(pat, new_sel, 1)
                break
    if t != orig:
        write_if_changed(pcs_cs, t)
        print("  [INPUT] Fallback físico Select (JoystickButton11/6/12/8) aplicado en scr_Panel_CharacterSelection.cs")

# 10d. Bloom.cs -> En modo Anamorphic/Combined (línea 235), limpiar temporary5 a negro antes de Blit(temporary5, temporary, ..., 2)
#      En PC Unity 5.3 temporary5 nunca recibe el renderTexture acumulado 4x (con clamp [0,1] de NoiseAndGrain el bloom 1x <= 0.20 < lensflareThreshold 0.30 -> 0);
#      limpiarlo a negro evita tanto basura de RT reciclado (v0.1.17 rayas blancas) como flares anamórficos rojos de pantalla completa (v0.1.18).
bloom_cs = os.path.join(assets, "Plugins/Assembly-CSharp-firstpass/UnityStandardAssets/ImageEffects/Bloom.cs")
if os.path.exists(bloom_cs):
    t = open(bloom_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_BLOOM_TEMP5_FIX_V2" not in t:
        new_blit = "Graphics.SetRenderTarget(temporary5); GL.Clear(false, true, Color.black); Graphics.Blit(temporary5, temporary, blurAndFlaresMaterial, 2); /* LOF_BLOOM_TEMP5_FIX_V2 */"
        for old_blit in (
            "Graphics.Blit(renderTexture, temporary, blurAndFlaresMaterial, 2); /* LOF_BLOOM_TEMP5_FIX_V1 */",
            "Graphics.Blit(temporary5, temporary, blurAndFlaresMaterial, 2);",
        ):
            if old_blit in t:
                t = t.replace(old_blit, new_blit, 1)
                break
    if t != orig:
        write_if_changed(bloom_cs, t)
        print("  [BLOOM] Corregido temporary5 en Bloom.cs (GL.Clear a negro en rama Anamorphic 1:1 PC)")

# 10e. Opción "LUZ SUAVE" (desactivada por defecto): mantener salas al brillo atenuado de sala superada (completedRoomLightIntensity)
room_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_Room.cs")
if os.path.exists(room_cs):
    t = open(room_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_DIM_COMBAT_LIGHTS_V1" not in t:
        helper = """\tprivate float[] _lofOrigLightIntensities;

\tpublic void ApplyPortLightMode() /* LOF_DIM_COMBAT_LIGHTS_V1 */
\t{
\t\tif (lights == null || lights.Count == 0) return;
\t\tif (_lofOrigLightIntensities == null || _lofOrigLightIntensities.Length != lights.Count)
\t\t{
\t\t\t_lofOrigLightIntensities = new float[lights.Count];
\t\t\tfor (int i = 0; i < lights.Count; i++)
\t\t\t\t_lofOrigLightIntensities[i] = (lights[i] != null) ? lights[i].intensity : 0f;
\t\t}
\t\tint lvl = scr_GameManager.levelIndex;
\t\tif (lvl < 1 || lvl == 6 || scr_MiscellaneousManager.Instance == null || scr_MiscellaneousManager.Instance.completedRoomLightIntensity == null) return;
\t\tint idx = lvl - 1;
\t\tif (idx >= scr_MiscellaneousManager.Instance.completedRoomLightIntensity.Length) return;
\t\tfloat dimmed = scr_MiscellaneousManager.Instance.completedRoomLightIntensity[idx];
\t\tbool wantDim = LoFPortExtras.DimCombatLights;
\t\tbool alreadyCleared = endButtonActivated || _LightDimming || (myConfig != null && myConfig.visited && !myConfig.containBossRune && myConfig.roomType == roomTypeEnum.Combat);
\t\tfor (int i = 0; i < lights.Count; i++)
\t\t{
\t\t\tif (lights[i] == null) continue;
\t\t\tif (wantDim)
\t\t\t\tlights[i].intensity = Mathf.Min(_lofOrigLightIntensities[i], dimmed);
\t\t\telse if (!alreadyCleared)
\t\t\t\tlights[i].intensity = _lofOrigLightIntensities[i];
\t\t}
\t}

\tprotected override void Start()"""
        if "\tprotected override void Start()" in t:
            t = t.replace("\tprotected override void Start()", helper, 1)
        old_start_end = "\t\tif (myConfig.mustSpawnLoot)\n\t\t{\n\t\t\tSpawnRoomSavedLoot();\n\t\t}\n\t}"
        new_start_end = "\t\tif (myConfig.mustSpawnLoot)\n\t\t{\n\t\t\tSpawnRoomSavedLoot();\n\t\t}\n\t\tApplyPortLightMode();\n\t}"
        if old_start_end in t:
            t = t.replace(old_start_end, new_start_end, 1)
        old_en = "\t\t\tCreateRoomStaticMesh();\n\t\t}\n\t}"
        new_en = "\t\t\tCreateRoomStaticMesh();\n\t\t}\n\t\tApplyPortLightMode();\n\t}"
        if old_en in t:
            t = t.replace(old_en, new_en, 1)
    if t != orig:
        write_if_changed(room_cs, t)
        print("  [PORT] Hook ApplyPortLightMode() (LUZ SUAVE) aplicado en scr_Room.cs")

rg_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_RoomGenerator.cs")
if os.path.exists(rg_cs):
    t = open(rg_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_DIM_COMBAT_LIGHTS_V1" not in t:
        old_rg = "\t\tgameObject.transform.parent = room.transform;\n\t}\n\n\tprivate void GenerateRoomFinalisation"
        new_rg = "\t\tgameObject.transform.parent = room.transform;\n\t\tif (_CurrentlyCreatedRoomScript != null) _CurrentlyCreatedRoomScript.ApplyPortLightMode(); /* LOF_DIM_COMBAT_LIGHTS_V1 */\n\t}\n\n\tprivate void GenerateRoomFinalisation"
        if old_rg in t:
            t = t.replace(old_rg, new_rg, 1)
    if t != orig:
        write_if_changed(rg_cs, t)
        print("  [PORT] Hook ApplyPortLightMode() aplicado en scr_RoomGenerator.cs")

# 10f. Optimización RAM: limitar HandleLog() de scr_PerformanceManager.cs a 200 entradas (evita fuga de RAM en partidas largas)
pm_cs = os.path.join(assets, "Scripts/Assembly-CSharp/scr_PerformanceManager.cs")
if os.path.exists(pm_cs):
    t = open(pm_cs, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    if "LOF_HANDLELOG_CAP_V1" not in t:
        old_hl = "\tprivate void HandleLog(string logString, string stackTrace, LogType type)\n\t{"
        new_hl = "\tprivate void HandleLog(string logString, string stackTrace, LogType type)\n\t{\n\t\t/* LOF_HANDLELOG_CAP_V1 */ if (type == LogType.Log && infoLists.Count >= 200) return;\n\t\tif (type == LogType.Error && errorLists.Count >= 200) return;"
        if old_hl in t:
            t = t.replace(old_hl, new_hl, 1)
    if t != orig:
        write_if_changed(pm_cs, t)
        print("  [PERF] Límite de memoria en HandleLog() aplicado en scr_PerformanceManager.cs")

# 10g. Auditoría release: limpiar trazas informativas temporales [LOF-LOAD]/[LOF-VPI]/[LOF-FMOD]/[LOF-AUDIO]/[LOF-CTRL]/[LOF-TUTO]/[LOF-Video]
#      manteniendo todos los Debug.LogError / Debug.LogWarning y el único log de arranque [LOF-BOOT].
trace_patterns = [
    r'^\s*(?:UnityEngine\.)?Debug\.Log\("\[(?:LOF-LOAD|LOF-VPI|LOF-AUDIO|LOF-CTRL|LOF-TUTO|LOF-Video)\][^"\n]*"[^;]*;[^\n]*\n',
    r'^\s*private bool _lofFirstUpd;\s*\n',
    r'^\s*if \(!_lofFirstUpd\) UnityEngine\.Debug\.Log\("\[LOF-FMOD\] FirstUpdate begin"\);\s*\n',
    r'^\s*if \(!_lofFirstUpd\) \{ _lofFirstUpd = true; UnityEngine\.Debug\.Log\("\[LOF-FMOD\] FirstUpdate done"\); \}\s*\n',
]
cleaned_logs = 0
for rel_cs in (
    "Scripts/Assembly-CSharp/scr_loadingSceneManager.cs",
    "Scripts/Assembly-CSharp/scr_TutorialManager.cs",
    "Scripts/Assembly-CSharp/scr_FateVideoManager.cs",
    "Scripts/Assembly-CSharp/scr_VideoPlayerInterface.cs",
    "Scripts/Assembly-CSharp/scr_VideoPlayerWindows.cs",
    "Scripts/Assembly-CSharp/LoF_AudioManager.cs",
    "Scripts/Assembly-CSharp/scr_PanelVolumes.cs",
    "Scripts/Assembly-CSharp/scr_GameManager.cs",
    "Scripts/Assembly-CSharp/scr_TutorialState.cs",
    "Plugins/Assembly-CSharp-firstpass/FMOD_StudioSystem.cs",
):
    fp = os.path.join(assets, rel_cs)
    if not os.path.exists(fp):
        continue
    t = open(fp, "r", encoding="utf-8", errors="ignore").read()
    orig = t
    for pat in trace_patterns:
        t = re.sub(pat, "", t, flags=re.M)
    if t != orig:
        write_if_changed(fp, t)
        cleaned_logs += 1
if cleaned_logs > 0:
    print(f"  [AUDIT] Trazas temporales de depuración limpiadas en {cleaned_logs} scripts")

# 10h. Escenas por nombre (imprescindible para APK genérica con escena 0 LoFBoot)
for rel_cs in (
    "Scripts/Assembly-CSharp/scr_loadingSceneManager.cs",
    "Scripts/Assembly-CSharp/scr_IntroSplash.cs",
):
    fp = os.path.join(assets, rel_cs)
    if not os.path.exists(fp):
        continue
    t = open(fp, "r", encoding="utf-8", errors="ignore").read()
    if "Application.LoadLevel(1);" in t:
        t = t.replace("Application.LoadLevel(1);", 'Application.LoadLevel("Start"); /* LOF_LOADLEVEL_BY_NAME */')
        write_if_changed(fp, t)
        print(f"  [GENERIC] LoadLevel(1) -> LoadLevel(\"Start\") en {os.path.basename(rel_cs)}")
PYEOF

echo "[LOF-PARCHES] Completado."
