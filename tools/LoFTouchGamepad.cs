// LoFTouchGamepad.cs — Gamepad táctil nativo con estética Leap of Fate (obsidiana/oro/cian arcano),
// transparencia en reposo y color sólido al tocar (incluyendo dirección individual en cruceta),
// auto-ocultación con mando físico salvo toque de pantalla, tamaño ajustable y puente Rewired completo.
using System;
using System.Collections.Generic;
using Rewired;
using UnityEngine;
using UnityEngine.UI;

public class LoFTouchGamepad : MonoBehaviour
{
    private static LoFTouchGamepad _instance;

    // Paleta Leap of Fate: obsidiana arcana + oro antiguo + cian mágico al pulsar
    private static readonly Color IdleFill = new Color(0.08f, 0.11f, 0.19f, 0.30f);
    private static readonly Color IdleRim = new Color(0.78f, 0.63f, 0.35f, 0.42f);
    private static readonly Color IdleText = new Color(0.95f, 0.89f, 0.74f, 0.52f);

    private static readonly Color ActiveFill = new Color(0.14f, 0.68f, 0.92f, 0.96f);
    private static readonly Color ActiveRim = new Color(1.00f, 0.85f, 0.45f, 1.00f);
    private static readonly Color ActiveText = new Color(1.00f, 1.00f, 1.00f, 1.00f);

    private static readonly Color DPadCenterIdle = new Color(0.08f, 0.11f, 0.19f, 0.28f);

    // Estado de botones virtuales (frame actual y previo para Down/Up)
    private static readonly Dictionary<string, bool> _currButtons = new Dictionary<string, bool>(StringComparer.Ordinal);
    private static readonly Dictionary<string, bool> _prevButtons = new Dictionary<string, bool>(StringComparer.Ordinal);
    private static readonly Dictionary<string, float> _axes = new Dictionary<string, float>(StringComparer.Ordinal);

    private static readonly string[] AllButtons =
    {
        "Accept", "Cancel", "BasicAttack", "Relic", "ControllerMobility", "ControllerGlyph",
        "Exit Button Left", "Exit Button Right", "TabLeft", "TabRight",
        "ShopBottom", "ShopRight", "ShopLeft", "ShopTop", "ShopReroll",
        "GlyphMenu", "Select", "Start", "Pause"
    };

    private Canvas _canvas;
    private GameObject _rootObj;
    private RectTransform _leftCluster;
    private RectTransform _rightCluster;
    private RectTransform _topLeftCluster;
    private RectTransform _topRightCluster;
    private RectTransform _topCenterCluster;

    // Cruceta (4 brazos independientes + zona táctil)
    private RectTransform _dpadZone;
    private Image _dpadUpFill, _dpadUpRim;
    private Image _dpadDownFill, _dpadDownRim;
    private Image _dpadLeftFill, _dpadLeftRim;
    private Image _dpadRightFill, _dpadRightRim;
    private int _dpadFingerId = -1;
    private Vector2 _dpadVec;

    // Stick derecho de apuntado
    private RectTransform _aimZone;
    private RectTransform _aimKnob;
    private Image _aimBgFill, _aimBgRim, _aimKnobFill, _aimKnobRim;
    private int _aimFingerId = -1;
    private Vector2 _aimVec;

    private class TouchBtn
    {
        public string label;
        public string[] actions;
        public RectTransform rect;
        public Image fill;
        public Image rim;
        public Text text;
        public bool pressed;
    }

    private readonly List<TouchBtn> _buttons = new List<TouchBtn>();

    private Sprite _circleSprite;
    private Sprite _ringSprite;
    private Sprite _pillSprite;
    private Sprite _pillRimSprite;
    private Sprite _dpadArmSprite;
    private Font _font;

    private bool _visible = true;
    private bool _visualsDirty = true;
    private bool _touchOverridePhysical;
    private float _lastAppliedScale = -1f;
    private int _lastMode = -1;
    private bool _prevStartPressed;
    private static bool _cachedHasPad;
    private static float _nextPadCheckTime = -1f;

    public static void EnsureExists()
    {
        if (_instance != null) return;
        GameObject go = new GameObject("LoFTouchGamepad");
        DontDestroyOnLoad(go);
        _instance = go.AddComponent<LoFTouchGamepad>();
    }

    public static void NotifyGamepadChanged()
    {
        _nextPadCheckTime = -1f;
    }

    public static void RefreshSettings()
    {
        EnsureExists();
        _nextPadCheckTime = -1f;
        if (_instance != null) _instance.ApplySettings(true);
    }

    public static bool IsAnyVirtualInputActive()
    {
        if (_instance == null || !_instance._visible) return false;
        if (_instance._dpadFingerId != -1 || _instance._aimFingerId != -1) return true;
        for (int i = 0; i < _instance._buttons.Count; i++)
        {
            if (_instance._buttons[i].pressed) return true;
        }
        return false;
    }

    // ======================== PUENTE REWIRED ========================

    public static float GetAxis(Player p, string actionName)
    {
        float real = 0f;
        if (p != null) { try { real = p.GetAxis(actionName); } catch { } }
        float virt = 0f;
        if (_axes.TryGetValue(actionName, out virt) && Mathf.Abs(virt) > Mathf.Abs(real))
            return virt;
        return real;
    }

    public static float GetAxisRaw(Player p, string actionName)
    {
        float real = 0f;
        if (p != null) { try { real = p.GetAxisRaw(actionName); } catch { } }
        float virt = 0f;
        if (_axes.TryGetValue(actionName, out virt) && Mathf.Abs(virt) > Mathf.Abs(real))
            return virt;
        return real;
    }

    public static bool GetButton(Player p, string actionName)
    {
        bool real = false;
        if (p != null) { try { real = p.GetButton(actionName); } catch { } }
        if (real) return true;
        bool virt;
        return _currButtons.TryGetValue(actionName, out virt) && virt;
    }

    public static bool GetButtonDown(Player p, string actionName)
    {
        bool real = false;
        if (p != null) { try { real = p.GetButtonDown(actionName); } catch { } }
        if (real) return true;
        bool c, pr;
        _currButtons.TryGetValue(actionName, out c);
        _prevButtons.TryGetValue(actionName, out pr);
        return c && !pr;
    }

    public static bool GetButtonUp(Player p, string actionName)
    {
        bool real = false;
        if (p != null) { try { real = p.GetButtonUp(actionName); } catch { } }
        if (real) return true;
        bool c, pr;
        _currButtons.TryGetValue(actionName, out c);
        _prevButtons.TryGetValue(actionName, out pr);
        return !c && pr;
    }

    // ======================== CICLO DE VIDA ========================

    private void Awake()
    {
        for (int i = 0; i < AllButtons.Length; i++)
        {
            _currButtons[AllButtons[i]] = false;
            _prevButtons[AllButtons[i]] = false;
        }
        BuildSprites();
        BuildCanvas();
        ApplySettings(true);
    }

    private void Update()
    {
        ApplySettings(false);
        UpdateVisibility();

        if (!_visible)
        {
            if (_visualsDirty)
            {
                for (int i = 0; i < AllButtons.Length; i++)
                {
                    string k = AllButtons[i];
                    _prevButtons[k] = false;
                    _currButtons[k] = false;
                }
                _axes["HorizontalMove"] = 0f;
                _axes["VerticalMove"] = 0f;
                _axes["HorizontalMenu"] = 0f;
                _axes["VerticalMenu"] = 0f;
                _axes["HorizontalAim"] = 0f;
                _axes["VerticalAim"] = 0f;
                ResetVisuals();
                _visualsDirty = false;
            }
            return;
        }

        _visualsDirty = true;
        // Copiar estado anterior
        for (int i = 0; i < AllButtons.Length; i++)
        {
            string k = AllButtons[i];
            _prevButtons[k] = _currButtons[k];
            _currButtons[k] = false;
        }
        _axes["HorizontalMove"] = 0f;
        _axes["VerticalMove"] = 0f;
        _axes["HorizontalMenu"] = 0f;
        _axes["VerticalMenu"] = 0f;
        _axes["HorizontalAim"] = 0f;
        _axes["VerticalAim"] = 0f;

        ProcessTouches();
        ApplyVirtualStates();
    }

    public static bool HasPhysicalGamepad()
    {
        return HasPhysicalGamepad(true);
    }

    private static bool HasPhysicalGamepad(bool forceRefresh)
    {
        float now = Time.unscaledTime;
        if (!forceRefresh && _nextPadCheckTime > 0f && now < _nextPadCheckTime)
            return _cachedHasPad;
        _nextPadCheckTime = now + 0.5f;

        bool found = false;
        try
        {
            if (ReInput.isReady && ReInput.controllers != null && ReInput.controllers.joystickCount > 0)
                found = true;
        }
        catch { }
        if (!found)
        {
            try
            {
                string[] names = Input.GetJoystickNames();
                if (names != null)
                {
                    for (int i = 0; i < names.Length; i++)
                    {
                        if (!string.IsNullOrEmpty(names[i]) && names[i].Trim().Length > 0)
                        {
                            found = true;
                            break;
                        }
                    }
                }
            }
            catch { }
        }
        _cachedHasPad = found;
        return found;
    }

    private bool PhysicalGamepadMovedThisFrame()
    {
        try
        {
            if (!ReInput.isReady || ReInput.players == null) return false;
            Player p = ReInput.players.GetPlayer(0);
            if (p == null || p.controllers.joystickCount == 0) return false;
            if (Mathf.Abs(p.GetAxis("HorizontalMove")) > 0.25f || Mathf.Abs(p.GetAxis("VerticalMove")) > 0.25f) return true;
            if (Mathf.Abs(p.GetAxis("HorizontalAim")) > 0.25f || Mathf.Abs(p.GetAxis("VerticalAim")) > 0.25f) return true;
            if (Mathf.Abs(p.GetAxis("HorizontalMenu")) > 0.25f || Mathf.Abs(p.GetAxis("VerticalMenu")) > 0.25f) return true;
            if (p.GetAnyButtonDown()) return true;
        }
        catch { }
        return false;
    }

    private void UpdateVisibility()
    {
        int mode = LoFPortExtras.TouchPadMode;
        bool hasPad = HasPhysicalGamepad(false);
        bool shouldShow;
        if (mode == 2) // Deshabilitado (solo efectivo si hay mando físico conectado; sin mando jamás bloquear el táctil)
        {
            shouldShow = !hasPad;
        }
        else if (mode == 1) // Siempre visible
        {
            shouldShow = true;
        }
        else // Mode 0: Auto (si hay mando físico, quitar salvo que toques la pantalla)
        {
            if (!hasPad)
            {
                _touchOverridePhysical = false;
                shouldShow = true;
            }
            else
            {
                if (Input.touchCount > 0)
                    _touchOverridePhysical = true;
                else if (PhysicalGamepadMovedThisFrame())
                    _touchOverridePhysical = false;
                shouldShow = _touchOverridePhysical;
            }
        }

        if (shouldShow != _visible)
        {
            _visible = shouldShow;
            if (_rootObj != null) _rootObj.SetActive(_visible);
            if (!_visible) _visualsDirty = true;
        }
    }

    private void ApplySettings(bool force)
    {
        float sc = LoFPortExtras.TouchPadScale;
        int mode = LoFPortExtras.TouchPadMode;
        if (!force && Mathf.Approximately(sc, _lastAppliedScale) && mode == _lastMode) return;
        _lastAppliedScale = sc;
        _lastMode = mode;

        Vector3 s = new Vector3(sc, sc, 1f);
        if (_leftCluster != null) _leftCluster.localScale = s;
        if (_rightCluster != null) _rightCluster.localScale = s;
        if (_topLeftCluster != null) _topLeftCluster.localScale = s;
        if (_topRightCluster != null) _topRightCluster.localScale = s;
        if (_topCenterCluster != null) _topCenterCluster.localScale = s;
    }

    private void ResetVisuals()
    {
        _dpadFingerId = -1;
        _dpadVec = Vector2.zero;
        _aimFingerId = -1;
        _aimVec = Vector2.zero;
        UpdateDPadVisuals(false, false, false, false);
        UpdateAimVisuals(false, Vector2.zero);
        for (int i = 0; i < _buttons.Count; i++)
        {
            _buttons[i].pressed = false;
            SetButtonVisual(_buttons[i], false);
        }
    }

    private void ProcessTouches()
    {
        for (int i = 0; i < _buttons.Count; i++) _buttons[i].pressed = false;

        bool dpadStillHeld = false;
        bool aimStillHeld = false;

        int count = Input.touchCount;
        for (int t = 0; t < count; t++)
        {
            Touch touch = Input.GetTouch(t);
            if (touch.phase == TouchPhase.Ended || touch.phase == TouchPhase.Canceled) continue;
            Vector2 pos = touch.position;

            // 1. Cruceta (D-Pad)
            if (_dpadFingerId == touch.fingerId || (_dpadFingerId == -1 && RectTransformUtility.RectangleContainsScreenPoint(_dpadZone, pos, null)))
            {
                _dpadFingerId = touch.fingerId;
                dpadStillHeld = true;
                Vector2 local;
                RectTransformUtility.ScreenPointToLocalPointInRectangle(_dpadZone, pos, null, out local);
                float maxR = _dpadZone.rect.width * 0.45f;
                Vector2 norm = local / Mathf.Max(1f, maxR);
                if (norm.magnitude > 1f) norm.Normalize();
                _dpadVec = norm;
                continue;
            }

            // 2. Stick derecho de apuntado
            if (_aimFingerId == touch.fingerId || (_aimFingerId == -1 && RectTransformUtility.RectangleContainsScreenPoint(_aimZone, pos, null)))
            {
                _aimFingerId = touch.fingerId;
                aimStillHeld = true;
                Vector2 local;
                RectTransformUtility.ScreenPointToLocalPointInRectangle(_aimZone, pos, null, out local);
                float maxR = _aimZone.rect.width * 0.42f;
                Vector2 norm = local / Mathf.Max(1f, maxR);
                if (norm.magnitude > 1f) norm.Normalize();
                _aimVec = norm;
                continue;
            }

            // 3. Botones discretos
            for (int b = 0; b < _buttons.Count; b++)
            {
                if (RectTransformUtility.RectangleContainsScreenPoint(_buttons[b].rect, pos, null))
                {
                    _buttons[b].pressed = true;
                    break;
                }
            }
        }

        if (!dpadStillHeld) { _dpadFingerId = -1; _dpadVec = Vector2.zero; }
        if (!aimStillHeld) { _aimFingerId = -1; _aimVec = Vector2.zero; }

        // Actualizar visual de cruceta: SOLO cogen color sólido las direcciones tocadas (soporta diagonales!)
        bool up = _dpadFingerId != -1 && _dpadVec.y > 0.28f;
        bool down = _dpadFingerId != -1 && _dpadVec.y < -0.28f;
        bool left = _dpadFingerId != -1 && _dpadVec.x < -0.28f;
        bool right = _dpadFingerId != -1 && _dpadVec.x > 0.28f;
        UpdateDPadVisuals(up, down, left, right);

        // Actualizar visual del stick derecho
        UpdateAimVisuals(_aimFingerId != -1, _aimVec);

        // Actualizar visual de cada botón (transparente en reposo -> sólido al tocar)
        for (int i = 0; i < _buttons.Count; i++)
        {
            SetButtonVisual(_buttons[i], _buttons[i].pressed);
        }
    }

    private void ApplyVirtualStates()
    {
        // Cruceta -> Movimiento y Menú
        if (_dpadFingerId != -1 && _dpadVec.magnitude > 0.18f)
        {
            _axes["HorizontalMove"] = _dpadVec.x;
            _axes["VerticalMove"] = _dpadVec.y;
            _axes["HorizontalMenu"] = _dpadVec.x;
            _axes["VerticalMenu"] = _dpadVec.y;
        }

        // Stick derecho -> Apuntado (y disparo si está empujado a fondo)
        if (_aimFingerId != -1 && _aimVec.magnitude > 0.16f)
        {
            _axes["HorizontalAim"] = _aimVec.x;
            _axes["VerticalAim"] = _aimVec.y;
            if (_aimVec.magnitude > 0.55f)
            {
                _currButtons["BasicAttack"] = true;
            }
        }

        // Botones -> acciones Rewired
        bool startNow = false;
        for (int i = 0; i < _buttons.Count; i++)
        {
            TouchBtn tb = _buttons[i];
            if (!tb.pressed) continue;
            for (int a = 0; a < tb.actions.Length; a++)
            {
                _currButtons[tb.actions[a]] = true;
                if (tb.actions[a] == "Start") startNow = true;
            }
        }

        // START también pausa en partida si el juego escucha Escape/Pause
        if (startNow && !_prevStartPressed)
        {
            try
            {
                if (scr_InGamePauseButton.canPause && scr_PanelManager.Instance != null)
                {
                    if (scr_PanelManager.Instance.GetPanel("Pause") == null && scr_PanelManager.Instance.GetPanel("Options") == null)
                    {
                        scr_InGamePauseButton pbtn = FindObjectOfType<scr_InGamePauseButton>();
                        if (pbtn != null) pbtn.SendMessage("OnClick", SendMessageOptions.DontRequireReceiver);
                    }
                }
            }
            catch { }
        }
        _prevStartPressed = startNow;
    }

    // ======================== VISUALES Y CONSTRUCCIÓN UI ========================

    private void UpdateDPadVisuals(bool up, bool down, bool left, bool right)
    {
        if (_dpadUpFill != null) { _dpadUpFill.color = up ? ActiveFill : IdleFill; _dpadUpRim.color = up ? ActiveRim : IdleRim; }
        if (_dpadDownFill != null) { _dpadDownFill.color = down ? ActiveFill : IdleFill; _dpadDownRim.color = down ? ActiveRim : IdleRim; }
        if (_dpadLeftFill != null) { _dpadLeftFill.color = left ? ActiveFill : IdleFill; _dpadLeftRim.color = left ? ActiveRim : IdleRim; }
        if (_dpadRightFill != null) { _dpadRightFill.color = right ? ActiveFill : IdleFill; _dpadRightRim.color = right ? ActiveRim : IdleRim; }
    }

    private void UpdateAimVisuals(bool active, Vector2 vec)
    {
        if (_aimBgFill != null) _aimBgFill.color = active ? new Color(0.08f, 0.14f, 0.24f, 0.55f) : IdleFill;
        if (_aimBgRim != null) _aimBgRim.color = active ? ActiveRim : IdleRim;
        if (_aimKnobFill != null) _aimKnobFill.color = active ? ActiveFill : IdleFill;
        if (_aimKnobRim != null) _aimKnobRim.color = active ? ActiveRim : IdleRim;
        if (_aimKnob != null && _aimZone != null)
        {
            float r = _aimZone.rect.width * 0.30f;
            _aimKnob.anchoredPosition = vec * r;
        }
    }

    private void SetButtonVisual(TouchBtn tb, bool active)
    {
        if (tb.fill != null) tb.fill.color = active ? ActiveFill : IdleFill;
        if (tb.rim != null) tb.rim.color = active ? ActiveRim : IdleRim;
        if (tb.text != null) tb.text.color = active ? ActiveText : IdleText;
    }

    private void BuildCanvas()
    {
        _font = Resources.GetBuiltinResource<Font>("Arial.ttf");

        GameObject cgo = new GameObject("LoF_TouchGamepad_Canvas");
        cgo.transform.SetParent(transform, false);
        _canvas = cgo.AddComponent<Canvas>();
        _canvas.renderMode = RenderMode.ScreenSpaceOverlay;
        _canvas.sortingOrder = 500;

        CanvasScaler cs = cgo.AddComponent<CanvasScaler>();
        cs.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
        cs.referenceResolution = new Vector2(1920f, 1080f);
        cs.matchWidthOrHeight = 0.5f;

        _rootObj = new GameObject("Root");
        _rootObj.transform.SetParent(cgo.transform, false);
        RectTransform rootRt = _rootObj.AddComponent<RectTransform>();
        rootRt.anchorMin = Vector2.zero;
        rootRt.anchorMax = Vector2.one;
        rootRt.offsetMin = Vector2.zero;
        rootRt.offsetMax = Vector2.zero;

        // 1. Cluster inferior izquierdo: CRUCETA (D-Pad 4 direcciones independientes)
        _leftCluster = CreateCluster("LeftCluster", rootRt, new Vector2(0f, 0f), new Vector2(0f, 0f), new Vector2(0f, 0f), new Vector2(46f, 46f));
        BuildDPad(_leftCluster, new Vector2(165f, 165f), 285f);

        // 2. Cluster inferior derecho: Botones A/B/X/Y + Stick derecho de apuntado
        _rightCluster = CreateCluster("RightCluster", rootRt, new Vector2(1f, 0f), new Vector2(1f, 0f), new Vector2(1f, 0f), new Vector2(-46f, 46f));
        // Diamante A/B/X/Y en esquina derecha
        CreateCircleBtn(_rightCluster, "A", new Vector2(-135f, 70f), 96f, new[] { "Accept", "ShopBottom" });
        CreateCircleBtn(_rightCluster, "B", new Vector2(-52f, 152f), 96f, new[] { "Cancel", "ShopRight" });
        CreateCircleBtn(_rightCluster, "X", new Vector2(-218f, 152f), 96f, new[] { "Exit Button Left", "Exit Button Right", "ShopLeft" });
        CreateCircleBtn(_rightCluster, "Y", new Vector2(-135f, 234f), 96f, new[] { "GlyphMenu", "ShopTop", "ShopReroll" });
        // Stick derecho de apuntado justo a la izquierda del diamante A/B/X/Y
        BuildAimStick(_rightCluster, new Vector2(-375f, 130f), 190f);

        // 3. Gatillos izquierdos arriba en la esquina superior izquierda (LB = Shadow Walk / TabLeft, LT = Exit / TabLeft)
        _topLeftCluster = CreateCluster("TopLeftCluster", rootRt, new Vector2(0f, 1f), new Vector2(0f, 1f), new Vector2(0f, 1f), new Vector2(22f, -18f));
        CreatePillBtn(_topLeftCluster, "LB", new Vector2(76f, -34f), new Vector2(134f, 58f), new[] { "ControllerMobility", "TabLeft" });
        CreatePillBtn(_topLeftCluster, "LT", new Vector2(222f, -34f), new Vector2(134f, 58f), new[] { "Exit Button Left", "TabLeft" });

        // 4. Gatillos derechos arriba en la esquina superior derecha (RB = Relic/Glyph / TabRight, RT = Disparo)
        _topRightCluster = CreateCluster("TopRightCluster", rootRt, new Vector2(1f, 1f), new Vector2(1f, 1f), new Vector2(1f, 1f), new Vector2(-22f, -18f));
        CreatePillBtn(_topRightCluster, "RB", new Vector2(-76f, -34f), new Vector2(134f, 58f), new[] { "ControllerGlyph", "TabRight" });
        CreatePillBtn(_topRightCluster, "RT", new Vector2(-222f, -34f), new Vector2(134f, 58f), new[] { "BasicAttack", "Relic" });

        // 5. Centro superior: SELECT y START
        _topCenterCluster = CreateCluster("TopCenterCluster", rootRt, new Vector2(0.5f, 1f), new Vector2(0.5f, 1f), new Vector2(0.5f, 1f), new Vector2(0f, -18f));
        CreatePillBtn(_topCenterCluster, "SELECT", new Vector2(-88f, -30f), new Vector2(136f, 48f), new[] { "Select" });
        CreatePillBtn(_topCenterCluster, "START", new Vector2(88f, -30f), new Vector2(136f, 48f), new[] { "Start", "Pause" });
    }

    private RectTransform CreateCluster(string name, RectTransform parent, Vector2 aMin, Vector2 aMax, Vector2 pivot, Vector2 pos)
    {
        GameObject go = new GameObject(name);
        go.transform.SetParent(parent, false);
        RectTransform rt = go.AddComponent<RectTransform>();
        rt.anchorMin = aMin;
        rt.anchorMax = aMax;
        rt.pivot = pivot;
        rt.anchoredPosition = pos;
        rt.sizeDelta = Vector2.zero;
        return rt;
    }

    private void BuildDPad(RectTransform parent, Vector2 center, float size)
    {
        GameObject zoneGo = new GameObject("DPad_Zone");
        zoneGo.transform.SetParent(parent, false);
        _dpadZone = zoneGo.AddComponent<RectTransform>();
        _dpadZone.anchoredPosition = center;
        _dpadZone.sizeDelta = new Vector2(size, size);

        // Centro decorativo translúcido
        GameObject hub = new GameObject("Hub");
        hub.transform.SetParent(_dpadZone, false);
        RectTransform hrt = hub.AddComponent<RectTransform>();
        hrt.sizeDelta = new Vector2(size * 0.30f, size * 0.30f);
        Image himg = hub.AddComponent<Image>();
        himg.sprite = _circleSprite;
        himg.color = DPadCenterIdle;
        himg.raycastTarget = false;

        float armW = size * 0.31f;
        float armH = size * 0.36f;
        float offset = size * 0.30f;

        CreateDPadArm(_dpadZone, "Up", new Vector2(0f, offset), new Vector2(armW, armH), 0f, out _dpadUpFill, out _dpadUpRim);
        CreateDPadArm(_dpadZone, "Down", new Vector2(0f, -offset), new Vector2(armW, armH), 180f, out _dpadDownFill, out _dpadDownRim);
        CreateDPadArm(_dpadZone, "Left", new Vector2(-offset, 0f), new Vector2(armW, armH), 90f, out _dpadLeftFill, out _dpadLeftRim);
        CreateDPadArm(_dpadZone, "Right", new Vector2(offset, 0f), new Vector2(armW, armH), -90f, out _dpadRightFill, out _dpadRightRim);
    }

    private void CreateDPadArm(RectTransform parent, string dirName, Vector2 pos, Vector2 size, float rotZ, out Image fillImg, out Image rimImg)
    {
        GameObject go = new GameObject("DPad_" + dirName);
        go.transform.SetParent(parent, false);
        RectTransform rt = go.AddComponent<RectTransform>();
        rt.anchoredPosition = pos;
        rt.sizeDelta = size;
        rt.localEulerAngles = new Vector3(0f, 0f, rotZ);

        fillImg = go.AddComponent<Image>();
        fillImg.sprite = _dpadArmSprite;
        fillImg.color = IdleFill;
        fillImg.raycastTarget = false;

        GameObject rimGo = new GameObject("Rim");
        rimGo.transform.SetParent(go.transform, false);
        RectTransform rrt = rimGo.AddComponent<RectTransform>();
        rrt.anchorMin = Vector2.zero;
        rrt.anchorMax = Vector2.one;
        rrt.offsetMin = Vector2.zero;
        rrt.offsetMax = Vector2.zero;
        rimImg = rimGo.AddComponent<Image>();
        rimImg.sprite = _pillRimSprite;
        rimImg.color = IdleRim;
        rimImg.raycastTarget = false;

        // Triángulo/flecha sutil
        CreateLabel(go.transform, "▲", 24, IdleText);
    }

    private void BuildAimStick(RectTransform parent, Vector2 pos, float size)
    {
        GameObject zgo = new GameObject("AimStick_Zone");
        zgo.transform.SetParent(parent, false);
        _aimZone = zgo.AddComponent<RectTransform>();
        _aimZone.anchoredPosition = pos;
        _aimZone.sizeDelta = new Vector2(size, size);

        _aimBgFill = zgo.AddComponent<Image>();
        _aimBgFill.sprite = _circleSprite;
        _aimBgFill.color = IdleFill;
        _aimBgFill.raycastTarget = false;

        GameObject rgo = new GameObject("Rim");
        rgo.transform.SetParent(zgo.transform, false);
        RectTransform rrt = rgo.AddComponent<RectTransform>();
        rrt.anchorMin = Vector2.zero;
        rrt.anchorMax = Vector2.one;
        rrt.offsetMin = Vector2.zero;
        rrt.offsetMax = Vector2.zero;
        _aimBgRim = rgo.AddComponent<Image>();
        _aimBgRim.sprite = _ringSprite;
        _aimBgRim.color = IdleRim;
        _aimBgRim.raycastTarget = false;

        GameObject kgo = new GameObject("Knob");
        kgo.transform.SetParent(zgo.transform, false);
        _aimKnob = kgo.AddComponent<RectTransform>();
        _aimKnob.anchoredPosition = Vector2.zero;
        _aimKnob.sizeDelta = new Vector2(size * 0.44f, size * 0.44f);
        _aimKnobFill = kgo.AddComponent<Image>();
        _aimKnobFill.sprite = _circleSprite;
        _aimKnobFill.color = IdleFill;
        _aimKnobFill.raycastTarget = false;

        GameObject krgo = new GameObject("KnobRim");
        krgo.transform.SetParent(kgo.transform, false);
        RectTransform krrt = krgo.AddComponent<RectTransform>();
        krrt.anchorMin = Vector2.zero;
        krrt.anchorMax = Vector2.one;
        krrt.offsetMin = Vector2.zero;
        krrt.offsetMax = Vector2.zero;
        _aimKnobRim = krgo.AddComponent<Image>();
        _aimKnobRim.sprite = _ringSprite;
        _aimKnobRim.color = IdleRim;
        _aimKnobRim.raycastTarget = false;

        CreateLabel(kgo.transform, "R", 26, IdleText);
    }

    private void CreateCircleBtn(RectTransform parent, string label, Vector2 pos, float diameter, string[] actions)
    {
        GameObject go = new GameObject("Btn_" + label);
        go.transform.SetParent(parent, false);
        RectTransform rt = go.AddComponent<RectTransform>();
        rt.anchoredPosition = pos;
        rt.sizeDelta = new Vector2(diameter, diameter);

        Image fill = go.AddComponent<Image>();
        fill.sprite = _circleSprite;
        fill.color = IdleFill;
        fill.raycastTarget = false;

        GameObject rgo = new GameObject("Rim");
        rgo.transform.SetParent(go.transform, false);
        RectTransform rrt = rgo.AddComponent<RectTransform>();
        rrt.anchorMin = Vector2.zero;
        rrt.anchorMax = Vector2.one;
        rrt.offsetMin = Vector2.zero;
        rrt.offsetMax = Vector2.zero;
        Image rim = rgo.AddComponent<Image>();
        rim.sprite = _ringSprite;
        rim.color = IdleRim;
        rim.raycastTarget = false;

        Text txt = CreateLabel(go.transform, label, 34, IdleText);
        _buttons.Add(new TouchBtn { label = label, actions = actions, rect = rt, fill = fill, rim = rim, text = txt });
    }

    private void CreatePillBtn(RectTransform parent, string label, Vector2 pos, Vector2 size, string[] actions)
    {
        GameObject go = new GameObject("Btn_" + label);
        go.transform.SetParent(parent, false);
        RectTransform rt = go.AddComponent<RectTransform>();
        rt.anchoredPosition = pos;
        rt.sizeDelta = size;

        Image fill = go.AddComponent<Image>();
        fill.sprite = _pillSprite;
        fill.color = IdleFill;
        fill.raycastTarget = false;

        GameObject rgo = new GameObject("Rim");
        rgo.transform.SetParent(go.transform, false);
        RectTransform rrt = rgo.AddComponent<RectTransform>();
        rrt.anchorMin = Vector2.zero;
        rrt.anchorMax = Vector2.one;
        rrt.offsetMin = Vector2.zero;
        rrt.offsetMax = Vector2.zero;
        Image rim = rgo.AddComponent<Image>();
        rim.sprite = _pillRimSprite;
        rim.color = IdleRim;
        rim.raycastTarget = false;

        int fs = label.Length > 3 ? 22 : 28;
        Text txt = CreateLabel(go.transform, label, fs, IdleText);
        _buttons.Add(new TouchBtn { label = label, actions = actions, rect = rt, fill = fill, rim = rim, text = txt });
    }

    private Text CreateLabel(Transform parent, string content, int fontSize, Color color)
    {
        GameObject tgo = new GameObject("Label");
        tgo.transform.SetParent(parent, false);
        RectTransform trt = tgo.AddComponent<RectTransform>();
        trt.anchorMin = Vector2.zero;
        trt.anchorMax = Vector2.one;
        trt.offsetMin = Vector2.zero;
        trt.offsetMax = Vector2.zero;
        Text txt = tgo.AddComponent<Text>();
        txt.font = _font;
        txt.text = content;
        txt.fontSize = fontSize;
        txt.fontStyle = FontStyle.Bold;
        txt.alignment = TextAnchor.MiddleCenter;
        txt.color = color;
        txt.raycastTarget = false;
        return txt;
    }

    // ======================== GENERADOR PROCEDURAL DE SPRITES ========================

    private void BuildSprites()
    {
        _circleSprite = MakeCircleSprite(128, false);
        _ringSprite = MakeCircleSprite(128, true);
        _pillSprite = MakeRoundedRectSprite(128, 64, 20, false);
        _pillRimSprite = MakeRoundedRectSprite(128, 64, 20, true);
        _dpadArmSprite = MakeRoundedRectSprite(96, 112, 18, false);
    }

    private Sprite MakeCircleSprite(int size, bool ringOnly)
    {
        Texture2D tex = new Texture2D(size, size, TextureFormat.RGBA32, false);
        tex.wrapMode = TextureWrapMode.Clamp;
        Color32[] px = new Color32[size * size];
        float half = size * 0.5f;
        float rOuter = half - 2f;
        float rInner = rOuter - 4.5f;
        for (int y = 0; y < size; y++)
        {
            for (int x = 0; x < size; x++)
            {
                float dx = x + 0.5f - half;
                float dy = y + 0.5f - half;
                float d = Mathf.Sqrt(dx * dx + dy * dy);
                float a;
                if (ringOnly)
                {
                    float outerA = Mathf.Clamp01(rOuter - d + 0.5f);
                    float innerA = Mathf.Clamp01(d - rInner + 0.5f);
                    a = outerA * innerA;
                }
                else
                {
                    a = Mathf.Clamp01(rOuter - d + 0.5f);
                }
                byte ab = (byte)Mathf.RoundToInt(a * 255f);
                px[y * size + x] = new Color32(255, 255, 255, ab);
            }
        }
        tex.SetPixels32(px);
        tex.Apply();
        return Sprite.Create(tex, new Rect(0, 0, size, size), new Vector2(0.5f, 0.5f), 100f);
    }

    private Sprite MakeRoundedRectSprite(int w, int h, float radius, bool rimOnly)
    {
        Texture2D tex = new Texture2D(w, h, TextureFormat.RGBA32, false);
        tex.wrapMode = TextureWrapMode.Clamp;
        Color32[] px = new Color32[w * h];
        float hw = w * 0.5f - 2f;
        float hh = h * 0.5f - 2f;
        float thick = 4f;
        for (int y = 0; y < h; y++)
        {
            for (int x = 0; x < w; x++)
            {
                float dx = Mathf.Abs(x + 0.5f - w * 0.5f) - (hw - radius);
                float dy = Mathf.Abs(y + 0.5f - h * 0.5f) - (hh - radius);
                float dist = Mathf.Sqrt(Mathf.Max(dx, 0f) * Mathf.Max(dx, 0f) + Mathf.Max(dy, 0f) * Mathf.Max(dy, 0f))
                           + Mathf.Min(Mathf.Max(dx, dy), 0f) - radius;
                float a;
                if (rimOnly)
                {
                    float outerA = Mathf.Clamp01(-dist + 0.5f);
                    float innerA = Mathf.Clamp01(dist + thick + 0.5f);
                    a = outerA * innerA;
                }
                else
                {
                    a = Mathf.Clamp01(-dist + 0.5f);
                }
                byte ab = (byte)Mathf.RoundToInt(a * 255f);
                px[y * w + x] = new Color32(255, 255, 255, ab);
            }
        }
        tex.SetPixels32(px);
        tex.Apply();
        return Sprite.Create(tex, new Rect(0, 0, w, h), new Vector2(0.5f, 0.5f), 100f);
    }
}
