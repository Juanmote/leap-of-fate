// LoFPortExtras.cs — Sección dedicada "Opciones del Port" (Filtros, Colores, Vibración, Gamepad táctil,
// Exportar/Importar partida), submenú "Trucos" (Invulnerable, Usos infinitos, Recursos infinitos,
// Desbloquear todo con backup/revertir sin bloquear cursor), y créditos "Ported by Juanmote".
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Threading;
using LoF;
using Rewired;
using UnityEngine;
using UnityEngine.Rendering;

public static class LoFPortExtras
{
    private const string PREF_FILTER = "LoF_Port_Filter";
    private const string PREF_COLOR = "LoF_Port_Color";
    private const string PREF_BRIGHTNESS = "LoF_Port_Brightness";
    private const string PREF_DIM_COMBAT_LIGHTS = "LoF_Port_DimCombatLights";
    private const string PREF_VIBRATION = "LoF_Port_Vibration";
    private const string PREF_INVULNERABLE = "LoF_Port_CheatInvuln";
    private const string PREF_INF_USES = "LoF_Port_CheatInfUses";
    private const string PREF_INF_RESOURCES = "LoF_Port_CheatInfRes";
    private const string PREF_UNLOCK_ALL = "LoF_Port_CheatUnlockAll";
    private const string PREF_TOUCHPAD_MODE = "LoF_Port_TouchPadMode";
    private const string PREF_TOUCHPAD_SCALE = "LoF_Port_TouchPadScale";

    public const int FILTER_COUNT = 6;
    public const int COLOR_COUNT = 6;
    public const int BRIGHTNESS_COUNT = 7;
    public const int BRIGHTNESS_DEFAULT_IDX = 4; // 100%
    public const int TOUCHPAD_MODE_COUNT = 3; // 0=Auto, 1=Always, 2=Disabled
    public const int TOUCHPAD_SCALE_COUNT = 5;

    private static readonly float[] BrightnessValues = { 0.60f, 0.70f, 0.80f, 0.90f, 1.00f, 1.10f, 1.20f };
    private static readonly string[] BrightnessLabels = { "60%", "70%", "80%", "90%", "100%", "110%", "120%" };
    private static readonly float[] TouchPadScales = { 0.70f, 0.85f, 1.00f, 1.15f, 1.30f };
    private static readonly string[] TouchPadScaleLabels = { "70%", "85%", "100%", "115%", "130%" };

    private static readonly string[] FilterNamesES = { "Original", "Nítido suav.", "Suave", "Scanlines", "CRT", "CRT curvo" };
    private static readonly string[] FilterNamesEN = { "Original", "Sharp Smooth", "Smooth", "Scanlines", "CRT", "Curved CRT" };
    private static readonly string[] ColorNamesES = { "Original", "TV antigua", "Vívido", "Noche", "Sepia", "Verde portátil" };
    private static readonly string[] ColorNamesEN = { "Original", "Old TV", "Vivid", "Night", "Sepia", "Handheld Green" };
    private static readonly string[] TouchModeNamesES = { "Auto (mando)", "Siempre", "Desactivado" };
    private static readonly string[] TouchModeNamesEN = { "Auto (gamepad)", "Always", "Disabled" };

    private static bool _loaded;
    private static int _filter;
    private static int _color;
    private static int _brightnessIdx = BRIGHTNESS_DEFAULT_IDX;
    private static bool _dimCombatLights;
    private static bool _vibration = true;
    private static bool _cheatInvulnerable;
    private static bool _cheatInfiniteUses;
    private static bool _cheatInfiniteResources;
    private static bool _cheatUnlockAll;
    private static int _touchPadMode = 0;
    private static int _touchPadScaleIdx = 2;

    private static float _lastShootVib = -10f;
    private static float _lastTpVib = -10f;
    private static float _lastDmgVib = -10f;

#if UNITY_ANDROID && !UNITY_EDITOR
    private static bool _vibInit;
    private static AndroidJavaObject _vibrator;
    private static AndroidJavaClass _vibEffectClass;
    private static int _sdkInt;
    private static readonly object _vibLock = new object();
    private static AutoResetEvent _vibEvent;
    private static Thread _vibThread;
    private static long _pendingVibMs;
    private static int _pendingVibAmp;
#endif

    public static void EnsureLoaded()
    {
        if (_loaded) return;
        _loaded = true;
        _filter = Mathf.Clamp(PlayerPrefs.GetInt(PREF_FILTER, 0), 0, FILTER_COUNT - 1);
        _color = Mathf.Clamp(PlayerPrefs.GetInt(PREF_COLOR, 0), 0, COLOR_COUNT - 1);
        _brightnessIdx = Mathf.Clamp(PlayerPrefs.GetInt(PREF_BRIGHTNESS, BRIGHTNESS_DEFAULT_IDX), 0, BRIGHTNESS_COUNT - 1);
        _dimCombatLights = PlayerPrefs.GetInt(PREF_DIM_COMBAT_LIGHTS, 0) != 0;
        _vibration = PlayerPrefs.GetInt(PREF_VIBRATION, 1) != 0;
        _cheatInvulnerable = PlayerPrefs.GetInt(PREF_INVULNERABLE, 0) != 0;
        _cheatInfiniteUses = PlayerPrefs.GetInt(PREF_INF_USES, 0) != 0;
        _cheatInfiniteResources = PlayerPrefs.GetInt(PREF_INF_RESOURCES, 0) != 0;
        _cheatUnlockAll = PlayerPrefs.GetInt(PREF_UNLOCK_ALL, 0) != 0;
        _touchPadMode = Mathf.Clamp(PlayerPrefs.GetInt(PREF_TOUCHPAD_MODE, 0), 0, TOUCHPAD_MODE_COUNT - 1);
        _touchPadScaleIdx = Mathf.Clamp(PlayerPrefs.GetInt(PREF_TOUCHPAD_SCALE, 2), 0, TOUCHPAD_SCALE_COUNT - 1);
        LoFPortPostFXRunner.EnsureExists();
        LoFTouchGamepad.EnsureExists();
    }

    public static int FilterIndex
    {
        get { EnsureLoaded(); return _filter; }
        set
        {
            EnsureLoaded();
            _filter = ((value % FILTER_COUNT) + FILTER_COUNT) % FILTER_COUNT;
            PlayerPrefs.SetInt(PREF_FILTER, _filter);
            PlayerPrefs.Save();
            LoFPortPostFXRunner.Refresh();
        }
    }

    public static int ColorIndex
    {
        get { EnsureLoaded(); return _color; }
        set
        {
            EnsureLoaded();
            _color = ((value % COLOR_COUNT) + COLOR_COUNT) % COLOR_COUNT;
            PlayerPrefs.SetInt(PREF_COLOR, _color);
            PlayerPrefs.Save();
            LoFPortPostFXRunner.Refresh();
        }
    }

    public static int BrightnessIndex
    {
        get { EnsureLoaded(); return _brightnessIdx; }
        set
        {
            EnsureLoaded();
            _brightnessIdx = ((value % BRIGHTNESS_COUNT) + BRIGHTNESS_COUNT) % BRIGHTNESS_COUNT;
            PlayerPrefs.SetInt(PREF_BRIGHTNESS, _brightnessIdx);
            PlayerPrefs.Save();
            LoFPortPostFXRunner.Refresh();
        }
    }

    public static float BrightnessValue
    {
        get { EnsureLoaded(); return BrightnessValues[Mathf.Clamp(_brightnessIdx, 0, BRIGHTNESS_COUNT - 1)]; }
    }

    public static string GetBrightnessLabel(int idx)
    {
        idx = Mathf.Clamp(idx, 0, BRIGHTNESS_COUNT - 1);
        return BrightnessLabels[idx];
    }

    public static bool DimCombatLights
    {
        get { EnsureLoaded(); return _dimCombatLights; }
        set
        {
            EnsureLoaded();
            _dimCombatLights = value;
            PlayerPrefs.SetInt(PREF_DIM_COMBAT_LIGHTS, _dimCombatLights ? 1 : 0);
            PlayerPrefs.Save();
            ApplyDimCombatLightsToActiveRooms();
        }
    }

    public static void ApplyDimCombatLightsToActiveRooms()
    {
        try
        {
            scr_Room[] rooms = UnityEngine.Object.FindObjectsOfType<scr_Room>();
            if (rooms == null) return;
            for (int i = 0; i < rooms.Length; i++)
            {
                if (rooms[i] != null) rooms[i].ApplyPortLightMode();
            }
        }
        catch { }
    }

    public static bool VibrationEnabled
    {
        get { EnsureLoaded(); return _vibration; }
        set
        {
            EnsureLoaded();
            _vibration = value;
            PlayerPrefs.SetInt(PREF_VIBRATION, _vibration ? 1 : 0);
            PlayerPrefs.Save();
            if (_vibration) VibrateMs(28, 120);
        }
    }

    public static int TouchPadMode
    {
        get { EnsureLoaded(); return _touchPadMode; }
        set
        {
            EnsureLoaded();
            _touchPadMode = ((value % TOUCHPAD_MODE_COUNT) + TOUCHPAD_MODE_COUNT) % TOUCHPAD_MODE_COUNT;
            PlayerPrefs.SetInt(PREF_TOUCHPAD_MODE, _touchPadMode);
            PlayerPrefs.Save();
            LoFTouchGamepad.RefreshSettings();
        }
    }

    public static int TouchPadScaleIndex
    {
        get { EnsureLoaded(); return _touchPadScaleIdx; }
        set
        {
            EnsureLoaded();
            _touchPadScaleIdx = ((value % TOUCHPAD_SCALE_COUNT) + TOUCHPAD_SCALE_COUNT) % TOUCHPAD_SCALE_COUNT;
            PlayerPrefs.SetInt(PREF_TOUCHPAD_SCALE, _touchPadScaleIdx);
            PlayerPrefs.Save();
            LoFTouchGamepad.RefreshSettings();
        }
    }

    public static float TouchPadScale
    {
        get { EnsureLoaded(); return TouchPadScales[Mathf.Clamp(_touchPadScaleIdx, 0, TOUCHPAD_SCALE_COUNT - 1)]; }
    }

    public static bool CheatInvulnerable
    {
        get { EnsureLoaded(); return _cheatInvulnerable; }
        set
        {
            EnsureLoaded();
            _cheatInvulnerable = value;
            PlayerPrefs.SetInt(PREF_INVULNERABLE, _cheatInvulnerable ? 1 : 0);
            PlayerPrefs.Save();
        }
    }

    public static bool CheatInfiniteUses
    {
        get { EnsureLoaded(); return _cheatInfiniteUses; }
        set
        {
            EnsureLoaded();
            _cheatInfiniteUses = value;
            PlayerPrefs.SetInt(PREF_INF_USES, _cheatInfiniteUses ? 1 : 0);
            PlayerPrefs.Save();
            if (_cheatInfiniteUses)
            {
                try
                {
                    if (scr_GOList.Instance != null)
                    {
                        scr_Avatar av = scr_GOList.Instance.GetCurrentAvatarScript();
                        if (av != null) av.ResetCharges();
                    }
                }
                catch { }
            }
        }
    }

    public static bool CheatInfiniteResources
    {
        get { EnsureLoaded(); return _cheatInfiniteResources; }
        set
        {
            EnsureLoaded();
            _cheatInfiniteResources = value;
            PlayerPrefs.SetInt(PREF_INF_RESOURCES, _cheatInfiniteResources ? 1 : 0);
            PlayerPrefs.Save();
            if (_cheatInfiniteResources)
            {
                try
                {
                    if (scr_GOList.Instance != null)
                    {
                        scr_Avatar av = scr_GOList.Instance.GetCurrentAvatarScript();
                        if (av != null)
                        {
                            if (av.keys < 99) av.keys = 99;
                            if (av.mana < 9999) av.mana = 9999;
                            if (av.powers < 99) av.powers = 99;
                        }
                    }
                }
                catch { }
            }
        }
    }

    public static bool CheatUnlockAllActive
    {
        get { EnsureLoaded(); return _cheatUnlockAll; }
    }

    public static bool IsSpanish()
    {
        try
        {
            string lang = Localization.language;
            if (!string.IsNullOrEmpty(lang))
            {
                string low = lang.ToLowerInvariant();
                if (low.Contains("span") || low.Contains("espa") || low == "es")
                    return true;
            }
        }
        catch { }
        return Application.systemLanguage == SystemLanguage.Spanish;
    }

    public static string GetFilterName(int idx)
    {
        idx = Mathf.Clamp(idx, 0, FILTER_COUNT - 1);
        return IsSpanish() ? FilterNamesES[idx] : FilterNamesEN[idx];
    }

    public static string GetColorName(int idx)
    {
        idx = Mathf.Clamp(idx, 0, COLOR_COUNT - 1);
        return IsSpanish() ? ColorNamesES[idx] : ColorNamesEN[idx];
    }

    public static string GetTouchPadModeName(int idx)
    {
        idx = Mathf.Clamp(idx, 0, TOUCHPAD_MODE_COUNT - 1);
        return IsSpanish() ? TouchModeNamesES[idx] : TouchModeNamesEN[idx];
    }

    public static string GetTouchPadScaleLabel(int idx)
    {
        idx = Mathf.Clamp(idx, 0, TOUCHPAD_SCALE_COUNT - 1);
        return TouchPadScaleLabels[idx];
    }

    // ======================== HÁPTICA ANDROID ========================

    public static void VibrateShoot()
    {
        if (!VibrationEnabled) return;
        float now = Time.unscaledTime;
        if (now - _lastShootVib < 0.085f) return;
        _lastShootVib = now;
        VibrateMs(16, 75);
    }

    public static void VibrateTeleport()
    {
        if (!VibrationEnabled) return;
        float now = Time.unscaledTime;
        if (now - _lastTpVib < 0.15f) return;
        _lastTpVib = now;
        VibrateMs(38, 165);
    }

    public static void VibrateDamage()
    {
        if (!VibrationEnabled) return;
        float now = Time.unscaledTime;
        if (now - _lastDmgVib < 0.18f) return;
        _lastDmgVib = now;
        VibrateMs(75, 240);
    }

    public static void VibrateMs(long ms, int amplitude)
    {
#if UNITY_ANDROID && !UNITY_EDITOR
        try
        {
            if (!_vibInit)
            {
                _vibInit = true;
                using (AndroidJavaClass ver = new AndroidJavaClass("android.os.Build$VERSION"))
                {
                    _sdkInt = ver.GetStatic<int>("SDK_INT");
                }
                using (AndroidJavaClass up = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (AndroidJavaObject act = up.GetStatic<AndroidJavaObject>("currentActivity"))
                {
                    if (act != null)
                    {
                        _vibrator = act.Call<AndroidJavaObject>("getSystemService", "vibrator");
                    }
                }
                if (_sdkInt >= 26)
                {
                    _vibEffectClass = new AndroidJavaClass("android.os.VibrationEffect");
                }
                if (_vibrator != null)
                {
                    _vibEvent = new AutoResetEvent(false);
                    _vibThread = new Thread(VibrateWorkerLoop);
                    _vibThread.IsBackground = true;
                    _vibThread.Name = "LoF_Haptics";
                    _vibThread.Start();
                }
            }
            if (_vibrator == null || _vibEvent == null) return;
            lock (_vibLock)
            {
                _pendingVibMs = ms;
                _pendingVibAmp = amplitude;
            }
            _vibEvent.Set();
        }
        catch { }
#endif
    }

#if UNITY_ANDROID && !UNITY_EDITOR
    private static void VibrateWorkerLoop()
    {
        try
        {
            AndroidJNI.AttachCurrentThread();
            while (true)
            {
                _vibEvent.WaitOne();
                long ms;
                int amp;
                lock (_vibLock)
                {
                    ms = _pendingVibMs;
                    amp = _pendingVibAmp;
                    _pendingVibMs = 0;
                }
                if (ms <= 0 || _vibrator == null) continue;
                try
                {
                    if (_sdkInt >= 26 && _vibEffectClass != null)
                    {
                        int clamped = Mathf.Clamp(amp, 1, 255);
                        using (AndroidJavaObject effect = _vibEffectClass.CallStatic<AndroidJavaObject>("createOneShot", ms, clamped))
                        {
                            _vibrator.Call("vibrate", effect);
                        }
                    }
                    else
                    {
                        _vibrator.Call("vibrate", ms);
                    }
                }
                catch { }
            }
        }
        catch { }
        finally
        {
            try { AndroidJNI.DetachCurrentThread(); } catch { }
        }
    }
#endif

    // ======================== DESBLOQUEAR TODO (REVERSIBLE SIN CONGELAR CURSOR) ========================

    private static string SaveLofPath { get { return Path.Combine(Application.persistentDataPath, "Save.LoF"); } }
    private static string SaveStatePath { get { return Path.Combine(Application.persistentDataPath, "Save.State"); } }
    private static string BackupLofPath { get { return Path.Combine(Application.persistentDataPath, "Save.LoF.unlock_backup"); } }
    private static string BackupStatePath { get { return Path.Combine(Application.persistentDataPath, "Save.State.unlock_backup"); } }

    /// <summary>
    /// Recarga limpia del save siguiendo exactamente el flujo nativo de scr_Button_DeleteData:
    /// LoadFile() + RePrepareFirstGame() + DeletePanel("Options") + EnableBlackFilter(false).
    /// NUNCA llama a SceneManager.LoadScene("Start") para evitar duplicar singletons DontDestroyOnLoad ni bloquear UICamera.
    /// </summary>
    public static bool ReloadSaveCleanly()
    {
        try
        {
            if (scr_SaveManager.instance != null)
            {
                MethodInfo loadMi = typeof(scr_SaveManager).GetMethod("LoadFile", BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public);
                if (loadMi != null) loadMi.Invoke(scr_SaveManager.instance, null);
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-SAVE] LoadFile warn: " + ex.Message); }

        try
        {
            if (scr_Player.Instance != null && scr_Player.Instance.karma != null)
            {
                scr_Player.Instance.karma.Load();
            }
        }
        catch { }

        bool inTitle = false;
        try
        {
            if (scr_GameManager.Instance != null && scr_GameManager.Instance.currentGameState != null)
            {
                inTitle = (scr_GameManager.Instance.currentGameState.currentLevelState == inGameState.NotInLevel);
            }
        }
        catch { }

        if (inTitle)
        {
            try
            {
                if (scr_GameManager.Instance != null) scr_GameManager.Instance.RePrepareFirstGame();
                if (scr_PanelManager.Instance != null)
                {
                    scr_PanelManager.Instance.DeletePanel("Options");
                    scr_PanelManager.Instance.EnableBlackFilter(false);
                }
                Debug.Log("[LOF-SAVE] Clean reload completed via RePrepareFirstGame (title screen).");
                return true;
            }
            catch (Exception ex) { Debug.LogWarning("[LOF-SAVE] RePrepareFirstGame warn: " + ex.Message); }
        }
        else
        {
            try
            {
                if (scr_GameManager.Instance != null) scr_GameManager.Instance.InitializeUnlocked();
                Debug.Log("[LOF-SAVE] Clean reload completed in-level.");
            }
            catch (Exception ex) { Debug.LogWarning("[LOF-SAVE] In-level reload warn: " + ex.Message); }
        }
        return false;
    }

    public static bool ToggleUnlockAll(out bool panelClosed)
    {
        EnsureLoaded();
        panelClosed = false;
        if (!_cheatUnlockAll)
        {
            // Hacer backup de la partida actual ANTES de desbloquear todo
            try
            {
                if (scr_SaveManager.instance != null) scr_SaveManager.instance.SaveFile();
            }
            catch { }
            try
            {
                if (!File.Exists(BackupLofPath) && File.Exists(SaveLofPath))
                {
                    File.Copy(SaveLofPath, BackupLofPath, true);
                }
                if (File.Exists(SaveStatePath))
                {
                    File.Copy(SaveStatePath, BackupStatePath, true);
                }
                else if (File.Exists(BackupStatePath))
                {
                    File.Delete(BackupStatePath);
                }
                Debug.Log("[LOF-CHEAT] Backup created before Unlock All.");
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[LOF-CHEAT] Backup warn: " + ex.Message);
            }

            ApplyUnlockAll(true);
            VibrateMs(45, 180);
            return true;
        }
        else
        {
            // Revertir: restaurar backup y recargar limpiamente SIN SceneManager.LoadScene
            _cheatUnlockAll = false;
            PlayerPrefs.SetInt(PREF_UNLOCK_ALL, 0);
            PlayerPrefs.Save();

            try
            {
                if (File.Exists(BackupLofPath))
                {
                    File.Copy(BackupLofPath, SaveLofPath, true);
                    File.Delete(BackupLofPath);
                }
                if (File.Exists(BackupStatePath))
                {
                    File.Copy(BackupStatePath, SaveStatePath, true);
                    File.Delete(BackupStatePath);
                }
                else if (File.Exists(SaveStatePath))
                {
                    File.Delete(SaveStatePath);
                }

                if (scr_GameManager.Instance != null)
                {
                    scr_GameManager.Instance.cheatAllCharactersUnlocked = false;
                    scr_GameManager.Instance.cheatHardUnlockedForAll = false;
                }
                if (scr_Player.Instance != null && scr_Player.Instance.karma != null)
                {
                    scr_Player.Instance.karma.freeBigMo = false;
                    scr_Player.Instance.karma.freeMukai = false;
                    scr_Player.Instance.karma.freeRasimov = false;
                }
                Debug.Log("[LOF-CHEAT] Backup restored and Unlock All reverted.");
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[LOF-CHEAT] Restore warn: " + ex.Message);
            }

            VibrateMs(30, 140);
            panelClosed = ReloadSaveCleanly();
            return false;
        }
    }

    public static void ApplyUnlockAll(bool persist)
    {
        EnsureLoaded();
        if (persist)
        {
            _cheatUnlockAll = true;
            PlayerPrefs.SetInt(PREF_UNLOCK_ALL, 1);
            PlayerPrefs.Save();
        }
        if (!_cheatUnlockAll) return;

        try
        {
            if (scr_GameManager.Instance != null)
            {
                scr_GameManager.Instance.cheatAllCharactersUnlocked = true;
                scr_GameManager.Instance.cheatHardUnlockedForAll = true;
                scr_GameManager.Instance.UnlockCharacter(CharacterEnum.All, true);
                scr_GameManager.Instance.UnlockDifficulty(2, CharacterEnum.All);
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-CHEAT] GameManager unlock warn: " + ex.Message); }

        try
        {
            if (scr_Player.Instance != null)
            {
                if (scr_Player.Instance.colorsUnlocked != null)
                {
                    for (int i = 0; i < scr_Player.Instance.colorsUnlocked.Count; i++)
                    {
                        scr_Player.Instance.colorsUnlocked[i] = true;
                    }
                }
                if (scr_Player.Instance.karma != null)
                {
                    scr_Player.Instance.karma.freeBigMo = true;
                    scr_Player.Instance.karma.freeMukai = true;
                    scr_Player.Instance.karma.freeRasimov = true;
                }
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-CHEAT] Player unlock warn: " + ex.Message); }

        try
        {
            if (scr_PermanentBuffManager.Instance != null)
            {
                string[] chars = { "Aeon", "BigMo", "Mukai", "Rasimov" };
                for (int i = 0; i < chars.Length; i++)
                {
                    scr_PermanentBuffManager.Instance.UnlockAll(chars[i]);
                }
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-CHEAT] PermanentBuffs unlock warn: " + ex.Message); }

        try
        {
            if (FateManager.Instance != null)
            {
                FateManager.Instance.UnlockAllFates();
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-CHEAT] Fates unlock warn: " + ex.Message); }

        try
        {
            if (scr_StatsManager.Instance != null && scr_StatsManager.Instance.achievements != null)
            {
                for (int i = 0; i < scr_StatsManager.Instance.achievements.Count; i++)
                {
                    scr_Achievement a = scr_StatsManager.Instance.achievements[i];
                    if (a != null && !a.completed)
                    {
                        a.completed = true;
                        a.ProcessUnlocks();
                    }
                }
            }
        }
        catch (Exception ex) { Debug.LogWarning("[LOF-CHEAT] Achievements unlock warn: " + ex.Message); }

        try
        {
            if (scr_SaveManager.instance != null)
            {
                scr_SaveManager.instance.SetBool("AeonFirstUnlock", true, false);
                scr_SaveManager.instance.SetBool("BigMoFirstUnlock", true, false);
                scr_SaveManager.instance.SetBool("MukaiFirstUnlock", true, false);
                scr_SaveManager.instance.SetBool("RasimovFirstUnlock", true, false);
            }
        }
        catch { }

        Debug.Log("[LOF-CHEAT] Unlock All applied.");
    }

    // ======================== EXPORTAR / IMPORTAR PARTIDAS GUARDADAS ========================

    public static bool ExportSaveData(out string shortStatus)
    {
        bool es = IsSpanish();
        try
        {
            if (scr_SaveManager.instance != null) scr_SaveManager.instance.SaveFile();
        }
        catch { }

        if (!File.Exists(SaveLofPath))
        {
            shortStatus = es ? "SIN PARTIDA" : "NO SAVE FOUND";
            return false;
        }

        string stamp = DateTime.Now.ToString("yyyyMMdd_HHmmss");
        string zipName = "LeapOfFate_Save_" + stamp + ".zip";

#if UNITY_ANDROID && !UNITY_EDITOR
        try
        {
            string tmpZip = Path.Combine(Application.temporaryCachePath, zipName);
            using (AndroidJavaObject fos = new AndroidJavaObject("java.io.FileOutputStream", tmpZip))
            using (AndroidJavaObject zos = new AndroidJavaObject("java.util.zip.ZipOutputStream", fos))
            {
                AddFileToJavaZip(zos, SaveLofPath, "Save.LoF");
                if (File.Exists(SaveStatePath)) AddFileToJavaZip(zos, SaveStatePath, "Save.State");
                zos.Call("finish");
                zos.Call("close");
            }

            int sdk = 0;
            using (AndroidJavaClass ver = new AndroidJavaClass("android.os.Build$VERSION"))
            {
                sdk = ver.GetStatic<int>("SDK_INT");
            }

            if (sdk >= 29)
            {
                using (AndroidJavaClass up = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (AndroidJavaObject act = up.GetStatic<AndroidJavaObject>("currentActivity"))
                using (AndroidJavaObject resolver = act.Call<AndroidJavaObject>("getContentResolver"))
                using (AndroidJavaObject cv = new AndroidJavaObject("android.content.ContentValues"))
                using (AndroidJavaClass downloads = new AndroidJavaClass("android.provider.MediaStore$Downloads"))
                {
                    cv.Call("put", "_display_name", zipName);
                    cv.Call("put", "mime_type", "application/zip");
                    cv.Call("put", "relative_path", "Download/LeapOfFate");
                    AndroidJavaObject extUri = downloads.GetStatic<AndroidJavaObject>("EXTERNAL_CONTENT_URI");
                    AndroidJavaObject itemUri = resolver.Call<AndroidJavaObject>("insert", extUri, cv);
                    if (itemUri != null)
                    {
                        using (AndroidJavaObject os = resolver.Call<AndroidJavaObject>("openOutputStream", itemUri))
                        {
                            byte[] data = File.ReadAllBytes(tmpZip);
                            os.Call("write", data);
                            os.Call("flush");
                            os.Call("close");
                        }
                        try { File.Delete(tmpZip); } catch { }
                        shortStatus = es ? "EXPORTADO OK" : "EXPORTED OK";
                        VibrateMs(35, 160);
                        Debug.Log("[LOF-SAVE] Exported save via MediaStore: Download/LeapOfFate/" + zipName);
                        return true;
                    }
                }
            }

            string dlDir = "/sdcard/Download/LeapOfFate";
            Directory.CreateDirectory(dlDir);
            File.Copy(tmpZip, Path.Combine(dlDir, zipName), true);
            try { File.Delete(tmpZip); } catch { }
            shortStatus = es ? "EXPORTADO OK" : "EXPORTED OK";
            VibrateMs(35, 160);
            return true;
        }
        catch (Exception ex)
        {
            Debug.LogError("[LOF-SAVE] Export error: " + ex);
            try
            {
                string expDir = Path.Combine(Application.persistentDataPath, "Export_" + stamp);
                Directory.CreateDirectory(expDir);
                File.Copy(SaveLofPath, Path.Combine(expDir, "Save.LoF"), true);
                if (File.Exists(SaveStatePath)) File.Copy(SaveStatePath, Path.Combine(expDir, "Save.State"), true);
                shortStatus = es ? "EXPORTADO (DATA)" : "EXPORTED (DATA)";
                return true;
            }
            catch
            {
                shortStatus = es ? "ERROR EXPORTAR" : "EXPORT ERROR";
                return false;
            }
        }
#else
        try
        {
            string expDir = Path.Combine(Application.persistentDataPath, "Export_" + stamp);
            Directory.CreateDirectory(expDir);
            File.Copy(SaveLofPath, Path.Combine(expDir, "Save.LoF"), true);
            if (File.Exists(SaveStatePath)) File.Copy(SaveStatePath, Path.Combine(expDir, "Save.State"), true);
            shortStatus = es ? "EXPORTADO OK" : "EXPORTED OK";
            return true;
        }
        catch
        {
            shortStatus = es ? "ERROR EXPORTAR" : "EXPORT ERROR";
            return false;
        }
#endif
    }

    public static bool ImportSaveData(out string shortStatus, out bool panelClosed)
    {
        bool es = IsSpanish();
        panelClosed = false;
        bool imported = false;

#if UNITY_ANDROID && !UNITY_EDITOR
        // 1. Buscar último LeapOfFate_Save_*.zip en MediaStore.Downloads (Android 10+)
        try
        {
            int sdk = 0;
            using (AndroidJavaClass ver = new AndroidJavaClass("android.os.Build$VERSION"))
                sdk = ver.GetStatic<int>("SDK_INT");

            if (sdk >= 29)
            {
                using (AndroidJavaClass up = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (AndroidJavaObject act = up.GetStatic<AndroidJavaObject>("currentActivity"))
                using (AndroidJavaObject resolver = act.Call<AndroidJavaObject>("getContentResolver"))
                using (AndroidJavaClass downloads = new AndroidJavaClass("android.provider.MediaStore$Downloads"))
                using (AndroidJavaClass contentUris = new AndroidJavaClass("android.content.ContentUris"))
                {
                    AndroidJavaObject extUri = downloads.GetStatic<AndroidJavaObject>("EXTERNAL_CONTENT_URI");
                    string[] proj = new string[] { "_id", "_display_name" };
                    string sel = "_display_name LIKE ?";
                    string[] selArgs = new string[] { "LeapOfFate_Save_%.zip" };
                    using (AndroidJavaObject cursor = resolver.Call<AndroidJavaObject>("query", extUri, proj, sel, selArgs, "date_modified DESC"))
                    {
                        if (cursor != null && cursor.Call<bool>("moveToFirst"))
                        {
                            long id = cursor.Call<long>("getLong", 0);
                            string dname = cursor.Call<string>("getString", 1);
                            AndroidJavaObject itemUri = contentUris.CallStatic<AndroidJavaObject>("withAppendedId", extUri, id);
                            using (AndroidJavaObject ins = resolver.Call<AndroidJavaObject>("openInputStream", itemUri))
                            {
                                if (ins != null)
                                {
                                    imported = ExtractJavaZipStream(ins);
                                    if (imported) Debug.Log("[LOF-SAVE] Imported from MediaStore: " + dname);
                                }
                            }
                        }
                    }
                }
            }
        }
        catch (Exception ex)
        {
            Debug.LogWarning("[LOF-SAVE] MediaStore import warn: " + ex.Message);
        }

        // 2. Fallback: /sdcard/Download/LeapOfFate/ (último .zip o Save.LoF suelto)
        if (!imported)
        {
            try
            {
                string dlDir = "/sdcard/Download/LeapOfFate";
                if (Directory.Exists(dlDir))
                {
                    string[] zips = Directory.GetFiles(dlDir, "LeapOfFate_Save_*.zip");
                    if (zips.Length > 0)
                    {
                        Array.Sort(zips);
                        string latest = zips[zips.Length - 1];
                        using (AndroidJavaObject fis = new AndroidJavaObject("java.io.FileInputStream", latest))
                        {
                            imported = ExtractJavaZipStream(fis);
                            if (imported) Debug.Log("[LOF-SAVE] Imported from file: " + latest);
                        }
                    }
                    else if (File.Exists(Path.Combine(dlDir, "Save.LoF")))
                    {
                        File.Copy(Path.Combine(dlDir, "Save.LoF"), SaveLofPath, true);
                        string st = Path.Combine(dlDir, "Save.State");
                        if (File.Exists(st)) File.Copy(st, SaveStatePath, true);
                        else if (File.Exists(SaveStatePath)) File.Delete(SaveStatePath);
                        imported = true;
                        Debug.Log("[LOF-SAVE] Imported raw Save.LoF from /sdcard/Download/LeapOfFate");
                    }
                }
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[LOF-SAVE] File import warn: " + ex.Message);
            }
        }
#endif

        // 3. Fallback universal: última carpeta Export_* en persistentDataPath
        if (!imported)
        {
            try
            {
                string[] dirs = Directory.GetDirectories(Application.persistentDataPath, "Export_*");
                if (dirs.Length > 0)
                {
                    Array.Sort(dirs);
                    string latestDir = dirs[dirs.Length - 1];
                    string lof = Path.Combine(latestDir, "Save.LoF");
                    if (File.Exists(lof))
                    {
                        File.Copy(lof, SaveLofPath, true);
                        string st = Path.Combine(latestDir, "Save.State");
                        if (File.Exists(st)) File.Copy(st, SaveStatePath, true);
                        else if (File.Exists(SaveStatePath)) File.Delete(SaveStatePath);
                        imported = true;
                        Debug.Log("[LOF-SAVE] Imported from persistentDataPath: " + latestDir);
                    }
                }
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[LOF-SAVE] Fallback import warn: " + ex.Message);
            }
        }

        if (!imported)
        {
            shortStatus = es ? "SIN BACKUP EN DOWNLOAD" : "NO BACKUP IN DOWNLOAD";
            return false;
        }

        VibrateMs(40, 175);
        panelClosed = ReloadSaveCleanly();
        shortStatus = es ? "IMPORTADO OK" : "IMPORTED OK";
        return true;
    }

#if UNITY_ANDROID && !UNITY_EDITOR
    private static void AddFileToJavaZip(AndroidJavaObject zos, string srcPath, string entryName)
    {
        byte[] bytes = File.ReadAllBytes(srcPath);
        using (AndroidJavaObject entry = new AndroidJavaObject("java.util.zip.ZipEntry", entryName))
        {
            zos.Call("putNextEntry", entry);
            zos.Call("write", bytes);
            zos.Call("closeEntry");
        }
    }

    private static bool ExtractJavaZipStream(AndroidJavaObject inputStream)
    {
        bool gotLof = false;
        bool gotState = false;
        string tmpLof = SaveLofPath + ".import_tmp";
        string tmpState = SaveStatePath + ".import_tmp";
        try
        {
            using (AndroidJavaObject zis = new AndroidJavaObject("java.util.zip.ZipInputStream", inputStream))
            {
                while (true)
                {
                    AndroidJavaObject entry = zis.Call<AndroidJavaObject>("getNextEntry");
                    if (entry == null) break;
                    string ename = entry.Call<string>("getName");
                    string target = null;
                    if (ename == "Save.LoF" || ename.EndsWith("/Save.LoF")) target = tmpLof;
                    else if (ename == "Save.State" || ename.EndsWith("/Save.State")) target = tmpState;

                    if (target != null)
                    {
                        using (AndroidJavaObject fos = new AndroidJavaObject("java.io.FileOutputStream", target))
                        {
                            sbyte[] buf = new sbyte[8192];
                            IntPtr readMethod = AndroidJNIHelper.GetMethodID(zis.GetRawClass(), "read", "([B)I");
                            IntPtr writeMethod = AndroidJNIHelper.GetMethodID(fos.GetRawClass(), "write", "([BII)V");
                            IntPtr jbuf = AndroidJNI.ToSByteArray(buf);
                            try
                            {
                                jvalue[] rArgs = new jvalue[1];
                                rArgs[0].l = jbuf;
                                jvalue[] wArgs = new jvalue[3];
                                wArgs[0].l = jbuf;
                                wArgs[1].i = 0;
                                while (true)
                                {
                                    int n = AndroidJNI.CallIntMethod(zis.GetRawObject(), readMethod, rArgs);
                                    if (n <= 0) break;
                                    wArgs[2].i = n;
                                    AndroidJNI.CallVoidMethod(fos.GetRawObject(), writeMethod, wArgs);
                                }
                            }
                            finally
                            {
                                AndroidJNI.DeleteLocalRef(jbuf);
                            }
                            fos.Call("flush");
                            fos.Call("close");
                        }
                        if (target == tmpLof) gotLof = true;
                        else if (target == tmpState) gotState = true;
                    }
                    zis.Call("closeEntry");
                    entry.Dispose();
                }
                zis.Call("close");
            }

            if (gotLof && File.Exists(tmpLof))
            {
                File.Copy(tmpLof, SaveLofPath, true);
                File.Delete(tmpLof);
                if (gotState && File.Exists(tmpState))
                {
                    File.Copy(tmpState, SaveStatePath, true);
                    File.Delete(tmpState);
                }
                else if (File.Exists(SaveStatePath))
                {
                    File.Delete(SaveStatePath);
                }
                return true;
            }
        }
        catch (Exception ex)
        {
            Debug.LogError("[LOF-SAVE] ExtractJavaZipStream error: " + ex);
        }
        try { if (File.Exists(tmpLof)) File.Delete(tmpLof); } catch { }
        try { if (File.Exists(tmpState)) File.Delete(tmpState); } catch { }
        return false;
    }
#endif

    // ======================== CRÉDITOS ========================

    public static void InjectCredits(scr_PanelCredits credits)
    {
        if (credits == null || credits.table == null) return;
        Transform tbl = credits.table.transform;
        if (tbl.Find("PortedByJuanmote_Credit") != null) return;

        Transform template = tbl.Find("Section_Thanks");
        if (template == null)
        {
            UILabel[] labels = tbl.GetComponentsInChildren<UILabel>(true);
            if (labels != null && labels.Length > 0)
            {
                template = labels[labels.Length - 1].transform;
            }
        }
        if (template == null) return;

        GameObject go = UnityEngine.Object.Instantiate(template.gameObject);
        go.name = "PortedByJuanmote_Credit";
        go.transform.parent = tbl;
        go.transform.localScale = template.localScale;
        go.transform.localRotation = Quaternion.identity;
        go.transform.localPosition = template.localPosition + new Vector3(0f, -450f, 0f);
        go.transform.SetAsLastSibling();

        UILocalize[] locs = go.GetComponentsInChildren<UILocalize>(true);
        for (int i = 0; i < locs.Length; i++) UnityEngine.Object.DestroyImmediate(locs[i]);

        UILabel lbl = go.GetComponent<UILabel>();
        if (lbl != null)
        {
            lbl.text = "\n\nANDROID PORT\nPorted by Juanmote\n\n";
            lbl.color = new Color(1f, 0.88f, 0.45f, 1f);
        }
        credits.table.repositionNow = true;
        credits.table.Reposition();
        Debug.Log("[LOF-CREDITS] Added 'Ported by Juanmote' at end of credits.");
    }

    // ======================== INYECTORES DE MENÚS NATIVOS ========================

    public static void InjectOptionsUI(scr_PanelVolumes panel)
    {
        EnsureLoaded();
        if (panel == null) return;
        LoFPortOptionsInjector inj = panel.GetComponent<LoFPortOptionsInjector>();
        if (inj == null) inj = panel.gameObject.AddComponent<LoFPortOptionsInjector>();
        inj.BuildOrRefresh(panel);
    }

    public static void InjectVideoUI(scr_PanelVideoSettings panel)
    {
        // Opciones de filtro y color ahora viven en la sección dedicada "OPCIONES PORT" dentro de Panel_Options
        EnsureLoaded();
    }

    public static void InjectControlsUI(ControllerInputAssignementManager mgr)
    {
        EnsureLoaded();
        if (mgr == null) return;
        LoFPortControlsInjector inj = mgr.GetComponent<LoFPortControlsInjector>();
        if (inj == null) inj = mgr.gameObject.AddComponent<LoFPortControlsInjector>();
        inj.BuildOrRefresh(mgr);
    }

    // Helpers compartidos para clonar botones NGUI de forma segura (sin SwapKeyboardControllerObject)
    internal static void StripLocalize(GameObject go)
    {
        UILocalize[] locs = go.GetComponentsInChildren<UILocalize>(true);
        for (int i = 0; i < locs.Length; i++) UnityEngine.Object.DestroyImmediate(locs[i]);
    }

    internal static void PlayClick()
    {
        try
        {
            if (LoF_AudioManager.Instance != null)
                LoF_AudioUtilities.PlaySFX(LoF_AudioManager.Instance.uiSFX.menuButton);
        }
        catch { }
    }

    internal static void WireNav(GameObject go, GameObject up, GameObject down, GameObject left, GameObject right)
    {
        if (go == null) return;
        UIKeyNavigation kn = go.GetComponent<UIKeyNavigation>();
        if (kn == null) kn = go.AddComponent<UIKeyNavigation>();
        kn.constraint = UIKeyNavigation.Constraint.Explicit;
        kn.onUp = up;
        kn.onDown = down;
        kn.onLeft = left;
        kn.onRight = right;
    }

    internal static GameObject CloneButton(Transform template, Transform parent, string name, Vector3 localPos, out UILabel labelOut, EventDelegate.Callback callback)
    {
        GameObject go = UnityEngine.Object.Instantiate(template.gameObject);
        go.name = name;
        go.transform.parent = parent;
        go.transform.localPosition = localPos;
        go.transform.localRotation = Quaternion.identity;
        go.transform.localScale = template.localScale;
        go.SetActive(true);

        StripLocalize(go);

        // CRÍTICO: Eliminar SwapKeyboardControllerObject y ControllerVisual para que NUNCA se muestre "B Back / A Select"
        SwapKeyboardControllerObject[] swaps = go.GetComponentsInChildren<SwapKeyboardControllerObject>(true);
        for (int i = 0; i < swaps.Length; i++) UnityEngine.Object.DestroyImmediate(swaps[i]);

        Transform cv = go.transform.Find("ControllerVisual");
        if (cv != null) UnityEngine.Object.DestroyImmediate(cv.gameObject);
        Transform bv = go.transform.Find("ButtonVisual");
        if (bv != null) bv.gameObject.SetActive(true);

        UIKeyNavigation kn = go.GetComponent<UIKeyNavigation>();
        if (kn != null)
        {
            kn.startsSelected = false;
            kn.onUp = null;
            kn.onDown = null;
            kn.onLeft = null;
            kn.onRight = null;
        }

        UIButton btn = go.GetComponent<UIButton>();
        if (btn != null)
        {
            btn.onClick.Clear();
            EventDelegate.Add(btn.onClick, callback);
        }

        labelOut = null;
        UILabel[] labels = go.GetComponentsInChildren<UILabel>(true);
        for (int i = 0; i < labels.Length; i++)
        {
            if (labels[i].gameObject.activeInHierarchy)
            {
                labelOut = labels[i];
                break;
            }
        }
        if (labelOut == null && labels.Length > 0) labelOut = labels[0];
        if (labelOut != null)
        {
            labelOut.overflowMethod = UILabel.Overflow.ShrinkContent;
            labelOut.maxLineCount = 1;
        }
        return go;
    }
}

// ============================================================================
// Post-FX Runner global (CommandBuffer AfterEverything sobre la cámara más alta)
// ============================================================================
public class LoFPortPostFXRunner : MonoBehaviour
{
    private static LoFPortPostFXRunner _instance;
    private static Material _mat;
    private static readonly Camera[] _camBuf = new Camera[16];

    private Camera _attachedCam;
    private CommandBuffer _cmd;
    private int _appliedFilter = -1;
    private int _appliedColor = -1;
    private int _appliedBrightness = -1;
    private float _nextCheckTime;

    public static void EnsureExists()
    {
        if (_instance != null) return;
        GameObject go = new GameObject("LoFPortPostFXRunner");
        DontDestroyOnLoad(go);
        _instance = go.AddComponent<LoFPortPostFXRunner>();
        _instance.SyncNow(true);
    }

    public static void Refresh()
    {
        EnsureExists();
        if (_instance != null)
        {
            _instance.enabled = true;
            _instance.SyncNow(true);
        }
    }

    private void Update()
    {
        if (Time.unscaledTime >= _nextCheckTime)
        {
            _nextCheckTime = Time.unscaledTime + 0.35f;
            SyncNow(false);
        }
    }

    private void OnDestroy() { Detach(); }

    private void Detach()
    {
        if (_attachedCam != null && _cmd != null)
        {
            try { _attachedCam.RemoveCommandBuffer(CameraEvent.AfterEverything, _cmd); } catch { }
        }
        _attachedCam = null;
    }

    private Camera FindTopScreenCamera()
    {
        int count = Camera.GetAllCameras(_camBuf);
        Camera best = null;
        float bestDepth = float.NegativeInfinity;
        for (int i = 0; i < count; i++)
        {
            Camera c = _camBuf[i];
            _camBuf[i] = null;
            if (c == null || !c.enabled || !c.gameObject.activeInHierarchy || c.targetTexture != null) continue;
            if (c.rect.width < 0.9f || c.rect.height < 0.9f) continue;
            if (c.depth >= bestDepth)
            {
                bestDepth = c.depth;
                best = c;
            }
        }
        return best;
    }

    private void SyncNow(bool force)
    {
        int f = LoFPortExtras.FilterIndex;
        int col = LoFPortExtras.ColorIndex;
        int br = LoFPortExtras.BrightnessIndex;

        if (f == 0 && col == 0 && br == LoFPortExtras.BRIGHTNESS_DEFAULT_IDX)
        {
            if (_attachedCam != null)
            {
                Detach();
                _appliedFilter = 0;
                _appliedColor = 0;
                _appliedBrightness = br;
            }
            enabled = false;
            return;
        }

        if (_mat == null)
        {
            Shader sh = Resources.Load<Shader>("LoFPortPostFX");
            if (sh == null) sh = Shader.Find("Hidden/LoFPortPostFX");
            if (sh != null)
            {
                _mat = new Material(sh);
                _mat.hideFlags = HideFlags.HideAndDontSave;
            }
        }
        if (_mat == null) return;

        Camera top = FindTopScreenCamera();
        if (top == null) return;

        if (force || _appliedFilter != f || _appliedColor != col || _appliedBrightness != br)
        {
            _mat.SetFloat("_Filter", (float)f);
            _mat.SetFloat("_ColorMode", (float)col);
            _mat.SetFloat("_Brightness", LoFPortExtras.BrightnessValue);
            _appliedFilter = f;
            _appliedColor = col;
            _appliedBrightness = br;
        }

        if (_attachedCam != top)
        {
            Detach();
            if (_cmd == null)
            {
                _cmd = new CommandBuffer();
                _cmd.name = "LoFPortPostFX";
                int tempId = Shader.PropertyToID("_LoFPortPostFXTemp");
                _cmd.GetTemporaryRT(tempId, -1, -1, 0, FilterMode.Bilinear);
                _cmd.Blit(BuiltinRenderTextureType.CurrentActive, tempId);
                _cmd.Blit(tempId, BuiltinRenderTextureType.CurrentActive, _mat);
                _cmd.ReleaseTemporaryRT(tempId);
            }
            top.AddCommandBuffer(CameraEvent.AfterEverything, _cmd);
            _attachedCam = top;
        }
    }
}

// ============================================================================
// 1. Inyector en Panel_Options: dos botones limpios y simétricos en y=-215:
//    - Izquierda (-307.8, -215): OPCIONES PORT (submenú limpio 2 columnas x 5 filas:
//      Filtro, Color, Brillo, Vibración, Mando táctil | Tamaño mando, Exportar, Importar, Luz suave, Atrás)
//    - Derecha (+360, -215): TRUCOS (Invulnerable, Usos infinitos, Recursos infinitos,
//      Desbloquear todo, Atrás)
// ============================================================================
public class LoFPortOptionsInjector : MonoBehaviour
{
    private bool _built;

    // Botones principales en Panel_Options
    private GameObject _btnPortObj;
    private GameObject _btnCheatsObj;
    private UILabel _lblPortBtn;
    private UILabel _lblCheatsBtn;

    // Sub-panel OPCIONES PORT
    private GameObject _portRoot;
    private UILabel _lblPortTitle;
    private UILabel _lblFilter;
    private UILabel _lblColor;
    private UILabel _lblBrightness;
    private UILabel _lblVibration;
    private UILabel _lblTouchMode;
    private UILabel _lblTouchScale;
    private UILabel _lblExport;
    private UILabel _lblImport;
    private UILabel _lblDimLight;
    private UILabel _lblPortBack;
    private GameObject _portFirstBtn;

    private string _exportFeedback;
    private float _exportFeedbackUntil;
    private string _importFeedback;
    private float _importFeedbackUntil;

    // Sub-panel TRUCOS
    private GameObject _cheatsRoot;
    private UILabel _lblCheatsTitle;
    private UILabel _lblCheatInvuln;
    private UILabel _lblCheatInfUses;
    private UILabel _lblCheatInfRes;
    private UILabel _lblCheatUnlockAll;
    private UILabel _lblCheatBack;
    private GameObject _cheatFirstBtn;

    private readonly List<GameObject> _hiddenWhileSub = new List<GameObject>();
    private int _activeSub; // 0 = ninguno, 1 = OPCIONES PORT, 2 = TRUCOS
    private Player _rewiredPlayer;

    public void BuildOrRefresh(scr_PanelVolumes panel)
    {
        if (!_built) BuildUI();
        if (_activeSub != 0) CloseSubPanel(false);
        RefreshLabels();
    }

    private void BuildUI()
    {
        Transform pcGroup = transform.Find("PC Only");
        Transform templateBtn = (pcGroup != null) ? pcGroup.Find("VideoOption_Button") : null;
        if (templateBtn == null)
        {
            UIButton[] btns = GetComponentsInChildren<UIButton>(true);
            for (int i = 0; i < btns.Length; i++)
            {
                if (btns[i].name.Contains("Video") || btns[i].name.Contains("Control"))
                {
                    templateBtn = btns[i].transform;
                    break;
                }
            }
        }
        if (templateBtn == null) return;

        _built = true;

        // Dos botones simétricos debajo de Música y Sonido (BrightnessSliderAndButton está desactivado siempre)
        _btnPortObj = LoFPortExtras.CloneButton(templateBtn, transform, "LoF_Port_Options_Button", new Vector3(-307.8f, -215f, -10f), out _lblPortBtn, OnClickOpenPort);
        _btnCheatsObj = LoFPortExtras.CloneButton(templateBtn, transform, "LoF_Port_Cheats_Button", new Vector3(360f, -215f, -10f), out _lblCheatsBtn, OnClickOpenCheats);

        // Conectar navegación izquierda/derecha entre OPCIONES PORT y TRUCOS (y arriba/abajo automáticos)
        if (_btnPortObj != null && _btnCheatsObj != null)
        {
            UIKeyNavigation knP = _btnPortObj.GetComponent<UIKeyNavigation>();
            UIKeyNavigation knC = _btnCheatsObj.GetComponent<UIKeyNavigation>();
            if (knP != null) { knP.constraint = UIKeyNavigation.Constraint.None; knP.onRight = _btnCheatsObj; }
            if (knC != null) { knC.constraint = UIKeyNavigation.Constraint.None; knC.onLeft = _btnPortObj; }
        }

        Transform titleTpl = transform.Find("OptionsLabel");

        // -------- SUB-PANEL 1: OPCIONES DEL PORT (2 columnas x 5 filas limpias) --------
        _portRoot = new GameObject("LoF_Port_SubPanel");
        _portRoot.transform.parent = transform;
        _portRoot.transform.localPosition = Vector3.zero;
        _portRoot.transform.localRotation = Quaternion.identity;
        _portRoot.transform.localScale = Vector3.one;
        _portRoot.layer = gameObject.layer;

        if (titleTpl != null)
        {
            GameObject tgo = Instantiate(titleTpl.gameObject);
            tgo.name = "PortTitleLabel";
            tgo.transform.parent = _portRoot.transform;
            tgo.transform.localPosition = titleTpl.localPosition;
            tgo.transform.localRotation = Quaternion.identity;
            tgo.transform.localScale = titleTpl.localScale;
            LoFPortExtras.StripLocalize(tgo);
            _lblPortTitle = tgo.GetComponent<UILabel>();
        }

        Vector3 s90 = Vector3.one * 0.90f;
        Vector3 s86 = Vector3.one * 0.86f;
        GameObject bFilter   = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Filter",   new Vector3(-325f, 195f, -10f),  out _lblFilter, OnClickFilter);
        GameObject bColor    = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Color",    new Vector3(-325f, 100f, -10f),  out _lblColor, OnClickColor);
        GameObject bBright   = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Bright",   new Vector3(-325f, 5f, -10f),    out _lblBrightness, OnClickBrightness);
        GameObject bVib      = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Vib",      new Vector3(-325f, -90f, -10f),  out _lblVibration, OnClickVibration);
        GameObject bTMode    = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_TMode",    new Vector3(-325f, -185f, -10f), out _lblTouchMode, OnClickTouchMode);

        GameObject bTScale   = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_TScale",   new Vector3(325f, 195f, -10f),   out _lblTouchScale, OnClickTouchScale);
        GameObject bExport   = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Export",   new Vector3(325f, 100f, -10f),   out _lblExport, OnClickExportSave);
        GameObject bImport   = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Import",   new Vector3(325f, 5f, -10f),     out _lblImport, OnClickImportSave);
        GameObject bDimLight = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_DimLight", new Vector3(325f, -90f, -10f),   out _lblDimLight, OnClickDimLight);
        GameObject bPBack    = LoFPortExtras.CloneButton(templateBtn, _portRoot.transform, "LoF_Port_Back",     new Vector3(325f, -185f, -10f),  out _lblPortBack, OnClickCloseSub);

        GameObject[] pBtns = { bFilter, bColor, bBright, bVib, bTMode, bTScale, bExport, bImport, bDimLight, bPBack };
        for (int i = 0; i < pBtns.Length; i++)
        {
            if (pBtns[i] != null) pBtns[i].transform.localScale = s86;
        }
        _portFirstBtn = bFilter;

        // Navegación explícita 2D en OPCIONES PORT (2x5 simétrico)
        LoFPortExtras.WireNav(bFilter,   bTMode,    bColor,    bTScale,   bTScale);
        LoFPortExtras.WireNav(bColor,    bFilter,   bBright,   bExport,   bExport);
        LoFPortExtras.WireNav(bBright,   bColor,    bVib,      bImport,   bImport);
        LoFPortExtras.WireNav(bVib,      bBright,   bTMode,    bDimLight, bDimLight);
        LoFPortExtras.WireNav(bTMode,    bVib,      bFilter,   bPBack,    bPBack);

        LoFPortExtras.WireNav(bTScale,   bPBack,    bExport,   bFilter,   bFilter);
        LoFPortExtras.WireNav(bExport,   bTScale,   bImport,   bColor,    bColor);
        LoFPortExtras.WireNav(bImport,   bExport,   bDimLight, bBright,   bBright);
        LoFPortExtras.WireNav(bDimLight, bImport,   bPBack,    bVib,      bVib);
        LoFPortExtras.WireNav(bPBack,    bDimLight, bTScale,   bTMode,    bTMode);

        _portRoot.SetActive(false);

        // -------- SUB-PANEL 2: TRUCOS (5 botones verticales limpios) --------
        _cheatsRoot = new GameObject("LoF_Port_CheatsSubPanel");
        _cheatsRoot.transform.parent = transform;
        _cheatsRoot.transform.localPosition = Vector3.zero;
        _cheatsRoot.transform.localRotation = Quaternion.identity;
        _cheatsRoot.transform.localScale = Vector3.one;
        _cheatsRoot.layer = gameObject.layer;

        if (titleTpl != null)
        {
            GameObject tgo = Instantiate(titleTpl.gameObject);
            tgo.name = "CheatsTitleLabel";
            tgo.transform.parent = _cheatsRoot.transform;
            tgo.transform.localPosition = titleTpl.localPosition;
            tgo.transform.localRotation = Quaternion.identity;
            tgo.transform.localScale = titleTpl.localScale;
            LoFPortExtras.StripLocalize(tgo);
            _lblCheatsTitle = tgo.GetComponent<UILabel>();
        }

        GameObject cInv = LoFPortExtras.CloneButton(templateBtn, _cheatsRoot.transform, "LoF_Cheat_Invulnerable", new Vector3(0f, 185f, -10f), out _lblCheatInvuln, OnClickInvulnerable);
        GameObject cUse = LoFPortExtras.CloneButton(templateBtn, _cheatsRoot.transform, "LoF_Cheat_InfiniteUses", new Vector3(0f, 90f, -10f),  out _lblCheatInfUses, OnClickInfiniteUses);
        GameObject cRes = LoFPortExtras.CloneButton(templateBtn, _cheatsRoot.transform, "LoF_Cheat_InfiniteRes",  new Vector3(0f, -5f, -10f),  out _lblCheatInfRes, OnClickInfiniteResources);
        GameObject cUnl = LoFPortExtras.CloneButton(templateBtn, _cheatsRoot.transform, "LoF_Cheat_UnlockAll",    new Vector3(0f, -100f, -10f), out _lblCheatUnlockAll, OnClickUnlockAll);
        GameObject cBck = LoFPortExtras.CloneButton(templateBtn, _cheatsRoot.transform, "LoF_Cheat_Back",         new Vector3(0f, -210f, -10f), out _lblCheatBack, OnClickCloseSub);

        GameObject[] cBtns = { cInv, cUse, cRes, cUnl, cBck };
        for (int i = 0; i < cBtns.Length; i++)
        {
            if (cBtns[i] != null) cBtns[i].transform.localScale = s90;
        }
        _cheatFirstBtn = cInv;

        LoFPortExtras.WireNav(cInv, cBck, cUse, null, null);
        LoFPortExtras.WireNav(cUse, cInv, cRes, null, null);
        LoFPortExtras.WireNav(cRes, cUse, cUnl, null, null);
        LoFPortExtras.WireNav(cUnl, cRes, cBck, null, null);
        LoFPortExtras.WireNav(cBck, cUnl, cInv, null, null);

        _cheatsRoot.SetActive(false);
    }

    private void OpenSubPanel(int subIdx)
    {
        if (_activeSub != 0) return;
        GameObject targetRoot = (subIdx == 1) ? _portRoot : _cheatsRoot;
        GameObject firstBtn = (subIdx == 1) ? _portFirstBtn : _cheatFirstBtn;
        if (targetRoot == null) return;

        LoFPortExtras.PlayClick();
        _activeSub = subIdx;
        _hiddenWhileSub.Clear();

        for (int i = 0; i < transform.childCount; i++)
        {
            GameObject ch = transform.GetChild(i).gameObject;
            if (ch == _portRoot || ch == _cheatsRoot || ch.name == "Box_Sprite") continue;
            if (ch.activeSelf)
            {
                ch.SetActive(false);
                _hiddenWhileSub.Add(ch);
            }
        }
        targetRoot.SetActive(true);
        RefreshLabels();
        if (firstBtn != null) UICamera.selectedObject = firstBtn;
    }

    private void CloseSubPanel(bool playSfx)
    {
        if (_activeSub == 0) return;
        int prevSub = _activeSub;
        if (playSfx) LoFPortExtras.PlayClick();
        _activeSub = 0;

        if (_portRoot != null) _portRoot.SetActive(false);
        if (_cheatsRoot != null) _cheatsRoot.SetActive(false);
        for (int i = 0; i < _hiddenWhileSub.Count; i++)
        {
            if (_hiddenWhileSub[i] != null) _hiddenWhileSub[i].SetActive(true);
        }
        _hiddenWhileSub.Clear();
        RefreshLabels();
        GameObject focusBack = (prevSub == 1) ? _btnPortObj : _btnCheatsObj;
        if (focusBack != null) UICamera.selectedObject = focusBack;
    }

    private void OnClickOpenPort() { OpenSubPanel(1); }
    private void OnClickOpenCheats() { OpenSubPanel(2); }
    private void OnClickCloseSub() { CloseSubPanel(true); }

    private void OnClickFilter()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.FilterIndex = LoFPortExtras.FilterIndex + 1;
        RefreshLabels();
    }

    private void OnClickColor()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.ColorIndex = LoFPortExtras.ColorIndex + 1;
        RefreshLabels();
    }

    private void OnClickBrightness()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.BrightnessIndex = LoFPortExtras.BrightnessIndex + 1;
        RefreshLabels();
    }

    private void OnClickDimLight()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.DimCombatLights = !LoFPortExtras.DimCombatLights;
        RefreshLabels();
    }

    private void OnClickVibration()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.VibrationEnabled = !LoFPortExtras.VibrationEnabled;
        RefreshLabels();
    }

    private void OnClickTouchMode()
    {
        LoFPortExtras.PlayClick();
        int next = (LoFPortExtras.TouchPadMode + 1) % LoFPortExtras.TOUCHPAD_MODE_COUNT;
        if (next == 2 && !LoFTouchGamepad.HasPhysicalGamepad())
        {
            // Sin mando físico conectado, nunca permitir Desactivado (solo Auto <-> Siempre)
            next = 0;
        }
        LoFPortExtras.TouchPadMode = next;
        RefreshLabels();
    }

    private void OnClickTouchScale()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.TouchPadScaleIndex = LoFPortExtras.TouchPadScaleIndex + 1;
        RefreshLabels();
    }

    private void OnClickExportSave()
    {
        LoFPortExtras.PlayClick();
        string msg;
        LoFPortExtras.ExportSaveData(out msg);
        _exportFeedback = msg;
        _exportFeedbackUntil = Time.unscaledTime + 4.0f;
        RefreshLabels();
    }

    private void OnClickImportSave()
    {
        LoFPortExtras.PlayClick();
        string msg;
        bool closed;
        LoFPortExtras.ImportSaveData(out msg, out closed);
        if (!closed)
        {
            _importFeedback = msg;
            _importFeedbackUntil = Time.unscaledTime + 4.0f;
            RefreshLabels();
        }
    }

    private void OnClickInvulnerable()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.CheatInvulnerable = !LoFPortExtras.CheatInvulnerable;
        RefreshLabels();
    }

    private void OnClickInfiniteUses()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.CheatInfiniteUses = !LoFPortExtras.CheatInfiniteUses;
        RefreshLabels();
    }

    private void OnClickInfiniteResources()
    {
        LoFPortExtras.PlayClick();
        LoFPortExtras.CheatInfiniteResources = !LoFPortExtras.CheatInfiniteResources;
        RefreshLabels();
    }

    private void OnClickUnlockAll()
    {
        LoFPortExtras.PlayClick();
        bool closed;
        LoFPortExtras.ToggleUnlockAll(out closed);
        if (!closed) RefreshLabels();
    }

    private void Update()
    {
        bool needRefresh = false;
        if (!string.IsNullOrEmpty(_exportFeedback) && Time.unscaledTime >= _exportFeedbackUntil)
        {
            _exportFeedback = null;
            needRefresh = true;
        }
        if (!string.IsNullOrEmpty(_importFeedback) && Time.unscaledTime >= _importFeedbackUntil)
        {
            _importFeedback = null;
            needRefresh = true;
        }
        if (needRefresh) RefreshLabels();

        if (_activeSub == 0) return;
        try
        {
            if (_rewiredPlayer == null && ReInput.isReady && ReInput.players != null)
                _rewiredPlayer = ReInput.players.GetPlayer(0);
            bool cancel = Input.GetKeyDown(KeyCode.Escape) || Input.GetKeyDown(KeyCode.JoystickButton1);
            if (!cancel && _rewiredPlayer != null)
                cancel = LoFTouchGamepad.GetButtonDown(_rewiredPlayer, "Cancel");
            if (cancel) CloseSubPanel(true);
        }
        catch { }
    }

    private void RefreshLabels()
    {
        bool es = LoFPortExtras.IsSpanish();
        string onTxt = es ? "SÍ" : "ON";
        string offTxt = es ? "NO" : "OFF";

        if (_lblPortBtn != null)
            _lblPortBtn.text = es ? "OPCIONES PORT" : "PORT OPTIONS";
        if (_lblCheatsBtn != null)
            _lblCheatsBtn.text = es ? "TRUCOS" : "CHEATS";

        // Sub-panel OPCIONES PORT
        if (_lblPortTitle != null)
            _lblPortTitle.text = es ? "OPCIONES DEL PORT" : "PORT OPTIONS";
        if (_lblFilter != null)
            _lblFilter.text = (es ? "FILTRO: " : "FILTER: ") + LoFPortExtras.GetFilterName(LoFPortExtras.FilterIndex);
        if (_lblColor != null)
            _lblColor.text = "COLOR: " + LoFPortExtras.GetColorName(LoFPortExtras.ColorIndex);
        if (_lblBrightness != null)
            _lblBrightness.text = (es ? "BRILLO: " : "BRIGHTNESS: ") + LoFPortExtras.GetBrightnessLabel(LoFPortExtras.BrightnessIndex);
        if (_lblVibration != null)
            _lblVibration.text = (es ? "VIBRACIÓN: " : "VIBRATION: ") + (LoFPortExtras.VibrationEnabled ? onTxt : offTxt);
        if (_lblTouchMode != null)
            _lblTouchMode.text = (es ? "MANDO TÁCTIL: " : "TOUCH PAD: ") + LoFPortExtras.GetTouchPadModeName(LoFPortExtras.TouchPadMode);
        if (_lblTouchScale != null)
            _lblTouchScale.text = (es ? "TAMAÑO MANDO: " : "PAD SIZE: ") + LoFPortExtras.GetTouchPadScaleLabel(LoFPortExtras.TouchPadScaleIndex);
        if (_lblExport != null)
            _lblExport.text = !string.IsNullOrEmpty(_exportFeedback) ? _exportFeedback : (es ? "EXPORTAR PARTIDA" : "EXPORT SAVE");
        if (_lblImport != null)
            _lblImport.text = !string.IsNullOrEmpty(_importFeedback) ? _importFeedback : (es ? "IMPORTAR PARTIDA" : "IMPORT SAVE");
        if (_lblDimLight != null)
            _lblDimLight.text = (es ? "LUZ SUAVE: " : "SOFT LIGHT: ") + (LoFPortExtras.DimCombatLights ? onTxt : offTxt);
        if (_lblPortBack != null)
            _lblPortBack.text = es ? "ATRÁS" : "BACK";

        // Sub-panel TRUCOS
        if (_lblCheatsTitle != null)
            _lblCheatsTitle.text = es ? "TRUCOS" : "CHEATS";
        if (_lblCheatInvuln != null)
            _lblCheatInvuln.text = "INVULNERABLE: " + (LoFPortExtras.CheatInvulnerable ? onTxt : offTxt);
        if (_lblCheatInfUses != null)
            _lblCheatInfUses.text = (es ? "USOS INFINITOS: " : "INFINITE USES: ") + (LoFPortExtras.CheatInfiniteUses ? onTxt : offTxt);
        if (_lblCheatInfRes != null)
            _lblCheatInfRes.text = (es ? "RECURSOS INF.: " : "INF. RESOURCES: ") + (LoFPortExtras.CheatInfiniteResources ? onTxt : offTxt);
        if (_lblCheatUnlockAll != null)
            _lblCheatUnlockAll.text = (es ? "DESBLOQUEAR TODO: " : "UNLOCK ALL: ") + (LoFPortExtras.CheatUnlockAllActive ? onTxt : offTxt);
        if (_lblCheatBack != null)
            _lblCheatBack.text = es ? "ATRÁS" : "BACK";
    }
}

// ============================================================================
// 2. Inyector en Panel_ControlsSettingsForController:
//    Solo oculta referencias a teclado/ratón (las opciones de vibración y mando táctil
//    viven limpiamente en OPCIONES PORT dentro de Panel_Options).
// ============================================================================
public class LoFPortControlsInjector : MonoBehaviour
{
    public bool IsSubMenuOpen { get { return false; } }

    public void BuildOrRefresh(ControllerInputAssignementManager mgr)
    {
        HideChild("Button - SeeKeyboard");
        HideChild("Button - SeeController");
    }

    private void HideChild(string childName)
    {
        Transform t = transform.Find(childName);
        if (t != null) t.gameObject.SetActive(false);
    }
}
