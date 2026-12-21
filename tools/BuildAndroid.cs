// Script de compilación para Android de Leap of Fate (Unity 2021.3.45f1 IL2CPP arm64 OpenGL ES 3).
using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEditor.Rendering;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;

public static class BuildAndroid
{
    const string BootScene = "Assets/PortAndroid/LoFBoot.unity";

    static void MakeBootScene()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(BootScene));
        var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        var cam = new GameObject("Camera").AddComponent<Camera>();
        cam.clearFlags = CameraClearFlags.SolidColor;
        cam.backgroundColor = Color.black;
        Type boot = AppDomain.CurrentDomain.GetAssemblies().Select(a => a.GetType("LoFBoot")).FirstOrDefault(t => t != null);
        if (boot == null) throw new Exception("No se encuentra LoFBoot");
        new GameObject("LoFBoot").AddComponent(boot);
        EditorSceneManager.SaveScene(scene, BootScene);
        AssetDatabase.Refresh();
        Debug.Log("[LOF] Escena de arranque LoFBoot creada");
    }

    static void ApplyPcTextureFormats()
    {
        string[] candidates = new[]
        {
            "/tools/generica/texformats.tsv",
            Path.GetFullPath(Path.Combine(Application.dataPath, "../../tools/generica/texformats.tsv")),
            Path.GetFullPath(Path.Combine(Application.dataPath, "../texformats.tsv"))
        };
        string tsv = candidates.FirstOrDefault(File.Exists);
        if (string.IsNullOrEmpty(tsv))
        {
            Debug.LogWarning("[LOF] No se encuentra texformats.tsv");
            return;
        }
        int n = 0;
        AssetDatabase.StartAssetEditing();
        try
        {
            foreach (string line in File.ReadAllLines(tsv))
            {
                if (line.Length == 0 || line[0] == '#') continue;
                string[] p = line.Split('\t');
                if (p.Length < 3) continue;
                var imp = AssetImporter.GetAtPath(p[0]) as TextureImporter;
                if (imp == null) continue;
                var fmt = (TextureImporterFormat)Enum.Parse(typeof(TextureImporterFormat), p[1]);
                var ps = imp.GetPlatformTextureSettings("Android");
                bool wantMip = p[2] == "1";
                if (ps.overridden && ps.format == fmt && ps.maxTextureSize == 8192 &&
                    ps.textureCompression == TextureImporterCompression.Uncompressed &&
                    imp.mipmapEnabled == wantMip && imp.npotScale == TextureImporterNPOTScale.None)
                {
                    n++;
                    continue;
                }
                ps.overridden = true;
                ps.format = fmt;
                ps.maxTextureSize = 8192;
                ps.textureCompression = TextureImporterCompression.Uncompressed;
                imp.SetPlatformTextureSettings(ps);
                imp.mipmapEnabled = wantMip;
                imp.npotScale = TextureImporterNPOTScale.None;
                imp.SaveAndReimport();
                n++;
            }
        }
        finally
        {
            AssetDatabase.StopAssetEditing();
        }
        AssetDatabase.Refresh();
        Debug.Log("[LOF] Formatos de PC aplicados a " + n + " texturas");
    }

    public static void Build()
    {
        try
        {
            EditorUserBuildSettings.SwitchActiveBuildTarget(BuildTargetGroup.Android, BuildTarget.Android);
            Debug.Log("[LOF] Unity " + Application.unityVersion + " | empresa '" + PlayerSettings.companyName + "' | producto '" + PlayerSettings.productName + "'");
            PlayerSettings.SetApplicationIdentifier(BuildTargetGroup.Android, "com.juanmote.leapoffate");

            string ver = Environment.GetEnvironmentVariable("APK_VERSION") ?? "1";
            int code; if (!int.TryParse(ver, out code)) code = 1;
            string verName = Environment.GetEnvironmentVariable("APK_VERSION_NAME");
            PlayerSettings.bundleVersion = string.IsNullOrEmpty(verName) ? "0.1." + code : verName;
            PlayerSettings.Android.bundleVersionCode = code;

            PlayerSettings.SetScriptingBackend(BuildTargetGroup.Android, ScriptingImplementation.IL2CPP);
            PlayerSettings.SetIl2CppCompilerConfiguration(BuildTargetGroup.Android, Il2CppCompilerConfiguration.Master);
            PlayerSettings.SetApiCompatibilityLevel(BuildTargetGroup.Android, ApiCompatibilityLevel.NET_4_6);
            PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARM64;
            PlayerSettings.Android.minSdkVersion = AndroidSdkVersions.AndroidApiLevel24;
            PlayerSettings.Android.targetSdkVersion = AndroidSdkVersions.AndroidApiLevelAuto;
            PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.Android, false);
            PlayerSettings.SetGraphicsAPIs(BuildTarget.Android, new[] { GraphicsDeviceType.OpenGLES3 });
            PlayerSettings.SetMobileMTRendering(BuildTargetGroup.Android, true);
            PlayerSettings.colorSpace = ColorSpace.Gamma;
            PlayerSettings.defaultInterfaceOrientation = UIOrientation.LandscapeLeft;
            PlayerSettings.allowedAutorotateToPortrait = false;
            PlayerSettings.allowedAutorotateToPortraitUpsideDown = false;
            PlayerSettings.Android.androidIsGame = true;
            PlayerSettings.Android.androidTVCompatibility = true;
            PlayerSettings.Android.startInFullscreen = true;
#if UNITY_2019_2_OR_NEWER
            PlayerSettings.Android.renderOutsideSafeArea = true;
            PlayerSettings.Android.optimizedFramePacing = true;
#endif
            PlayerSettings.SplashScreen.show = false;
            PlayerSettings.defaultCursor = null;
            PlayerSettings.SetStackTraceLogType(LogType.Log, StackTraceLogType.None);
            PlayerSettings.SetStackTraceLogType(LogType.Warning, StackTraceLogType.None);
            EditorUserBuildSettings.buildAppBundle = false;
            bool generic = Environment.GetEnvironmentVariable("LOF_GENERIC") == "1";
            PlayerSettings.Android.useAPKExpansionFiles = generic;

            // Copiar TierSettings desde Standalone (PC) a Android (BuildTargetGroup.Android = 7)
            foreach (GraphicsTier tier in new[] { GraphicsTier.Tier1, GraphicsTier.Tier2, GraphicsTier.Tier3 })
            {
                TierSettings pcTs = EditorGraphicsSettings.GetTierSettings(BuildTargetGroup.Standalone, tier);
                EditorGraphicsSettings.SetTierSettings(BuildTargetGroup.Android, tier, pcTs);
            }
            Debug.Log("[LOF] TierSettings copiados de Standalone a Android");

            // Icono de app y juego (cabeza de Aeon centrada)
            string iconPath = "Assets/AppIcon/app_icon.png";
            if (File.Exists(iconPath))
            {
                TextureImporter ti = AssetImporter.GetAtPath(iconPath) as TextureImporter;
                if (ti != null)
                {
                    ti.textureType = TextureImporterType.Default;
                    ti.npotScale = TextureImporterNPOTScale.None;
                    ti.mipmapEnabled = false;
                    ti.isReadable = true;
                    ti.alphaIsTransparency = true;
                    ti.textureCompression = TextureImporterCompression.Uncompressed;
                    ti.SaveAndReimport();
                }
                Texture2D iconTex = AssetDatabase.LoadAssetAtPath<Texture2D>(iconPath);
                if (iconTex != null)
                {
                    PlayerSettings.SetIconsForTargetGroup(BuildTargetGroup.Unknown, new[] { iconTex });
                    var legacyIcons = PlayerSettings.GetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Legacy);
                    for (int i = 0; i < legacyIcons.Length; i++) legacyIcons[i].SetTexture(iconTex);
                    PlayerSettings.SetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Legacy, legacyIcons);

                    var roundIcons = PlayerSettings.GetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Round);
                    for (int i = 0; i < roundIcons.Length; i++) roundIcons[i].SetTexture(iconTex);
                    PlayerSettings.SetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Round, roundIcons);

                    var adaptiveIcons = PlayerSettings.GetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Adaptive);
                    for (int i = 0; i < adaptiveIcons.Length; i++) adaptiveIcons[i].SetTextures(iconTex, iconTex);
                    PlayerSettings.SetPlatformIcons(BuildTargetGroup.Android, UnityEditor.Android.AndroidPlatformIconKind.Adaptive, adaptiveIcons);
                    Debug.Log("[LOF] Icono Android configurado: " + iconPath + " (" + iconTex.width + "x" + iconTex.height + ")");
                }
            }

            // Keystore persistente del usuario (alias mod)
            string ks = Environment.GetEnvironmentVariable("ANDROID_KEYSTORE_PATH");
            string kp = Environment.GetEnvironmentVariable("ANDROID_KEYSTORE_PASS");
            string ka = Environment.GetEnvironmentVariable("ANDROID_KEY_ALIAS");
            if (!string.IsNullOrEmpty(ks) && File.Exists(ks) && !string.IsNullOrEmpty(kp) && !string.IsNullOrEmpty(ka))
            {
                PlayerSettings.Android.keystoreName = ks;
                PlayerSettings.Android.keystorePass = kp;
                PlayerSettings.Android.keyaliasName = ka;
                PlayerSettings.Android.keyaliasPass = kp;
                PlayerSettings.Android.useCustomKeystore = true;
                Debug.Log("[LOF] Firmando con keystore propio (alias " + ka + ")");
            }
            else
            {
                Debug.LogWarning("[LOF] Sin keystore: firma de depuración");
            }

            // Escenas en el orden exacto de BuildSettings del PC
            string[] orderedScenes = new[]
            {
                "Assets/Scene/LOADSCENE.unity",
                "Assets/Scene/Start.unity",
                "Assets/Scene/Tutorial.unity",
                "Assets/Scene/Lobby_Act1.unity",
                "Assets/Scene/Lobby_Act2.unity",
                "Assets/Scene/Empty.unity",
                "Assets/Scene/Tutorial_PC.unity",
                "Assets/Scene/FirstDeath.unity"
            };
            string[] scenes = orderedScenes.Where(File.Exists).ToArray();
            if (scenes.Length == 0)
            {
                // Fallback si AssetRipper las colocó en Assets/Scenes/
                scenes = AssetDatabase.FindAssets("t:Scene", new[] { "Assets" })
                    .Select(AssetDatabase.GUIDToAssetPath)
                    .Where(p => p.EndsWith(".unity", StringComparison.OrdinalIgnoreCase))
                    .ToArray();
            }
            if (generic)
            {
                ApplyPcTextureFormats();
                MakeBootScene();
                scenes = new[] { BootScene }.Concat(scenes).ToArray();
                Debug.Log("[LOF] Modo APK genérica (split binary APK + OBB)");
            }
            EditorBuildSettings.scenes = scenes.Select(p => new EditorBuildSettingsScene(p, true)).ToArray();
            Debug.Log("[LOF] Escenas en build (" + scenes.Length + "): " + string.Join(", ", scenes));

            string outPath = Path.GetFullPath(Path.Combine(Application.dataPath, "../../build/LeapOfFate.apk"));
            Directory.CreateDirectory(Path.GetDirectoryName(outPath));
            AssetDatabase.SaveAssets();

            BuildOptions buildOpts = generic ? BuildOptions.None : BuildOptions.CompressWithLz4HC;
            BuildReport r = BuildPipeline.BuildPlayer(scenes, outPath, BuildTarget.Android, buildOpts);
            Debug.Log("[LOF] Resultado: " + r.summary.result + " errores=" + r.summary.totalErrors + " tamaño=" + r.summary.totalSize);
            foreach (var st in r.steps)
                foreach (var m in st.messages)
                    if (m.type == LogType.Error || m.type == LogType.Exception)
                    {
                        string c = (m.content ?? "").Replace("\r", "").Replace("\n", " | ");
                        Debug.Log("[LOF-ERR] " + st.name + ": " + (c.Length > 400 ? c.Substring(0, 400) : c));
                    }
            EditorApplication.Exit(r.summary.result == BuildResult.Succeeded ? 0 : 1);
        }
        catch (Exception e)
        {
            Debug.LogError("[LOF] Excepción: " + e);
            EditorApplication.Exit(1);
        }
    }
}

public class LeapOfFateGradleManifestPostProcessor : UnityEditor.Android.IPostGenerateGradleAndroidProject
{
    public int callbackOrder { get { return 999; } }

    public void OnPostGenerateGradleAndroidProject(string path)
    {
        string[] manifests = new[]
        {
            Path.Combine(path, "src/main/AndroidManifest.xml"),
            Path.Combine(path, "../launcher/src/main/AndroidManifest.xml")
        };
        foreach (string mf in manifests)
        {
            if (!File.Exists(mf)) continue;
            string txt = File.ReadAllText(mf);
            string orig = txt;
            txt = txt.Replace("android:resizeableActivity=\"false\"", "android:resizeableActivity=\"true\"");
            txt = txt.Replace("android:screenOrientation=\"landscape\"", "android:screenOrientation=\"sensorLandscape\"");
            if (txt != orig)
            {
                File.WriteAllText(mf, txt);
                Debug.Log("[LOF] Parcheado AndroidManifest post-Gradle: " + mf);
            }
        }
    }
}
