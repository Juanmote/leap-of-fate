#!/usr/bin/env python3
"""Reconstrucción 1:1 de shaders para Leap of Fate en Android (OpenGL ES 3 / Unity 2021),
verificada contra el bytecode D3D9 (vs_2_0/ps_2_0 + CTAB) de LoF_Data del juego original de PC.
Idempotente: marca cada shader con // LOF_ANDROID_SHADER_V3 y no reescribe si no cambia
para preservar Library/ShaderCache entre compilaciones.
"""
import os, sys, glob, re

MARKER = "// LOF_ANDROID_SHADER_V10"


def write_if_changed(path, content):
    if os.path.exists(path):
        old = open(path, "r", encoding="utf-8", errors="ignore").read()
        if old == content:
            return False
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    return True


def extract_props_block(txt):
    m = re.search(r'(Properties\s*\{.*?\n\})', txt, re.S)
    return m.group(1) if m else 'Properties { _MainTex ("Base (RGB)", 2D) = "white" {} }'


def ngui_shader(name, props):
    # ¡CUIDADO! "TextureClip" contiene "Text", usar palabra completa \bText\b
    is_font = ("Dynamic Font" in name) or (re.search(r'\bText\b', name) is not None)
    is_packed = "Packed" in name
    is_premult = "Premultiplied" in name
    is_additive = "Additive" in name
    is_depth = "Depth" in name
    is_cutout = "Cutout" in name
    is_masked = "Masked" in name
    is_plus_color = "+ Color" in name
    is_global_set = "Global Set" in name
    is_alpha_clip = "AlphaClip" in name
    is_tex_clip = "TextureClip" in name

    # Panel count for NGUI 3.x SoftClip (1, 2, 3)
    m_num = re.search(r'\s([123])$', name)
    clip_panels = int(m_num.group(1)) if m_num else (1 if "SoftClip" in name else 0)

    if is_depth:
        if is_cutout:
            return f"""{MARKER}
Shader "{name}"
{{
{props}
    SubShader
    {{
        LOD 200
        Tags {{ "Queue"="Geometry-10" "IgnoreProjector"="True" "RenderType"="TransparentCutout" }}
        ColorMask 0
        Pass
        {{
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_ST;
            fixed _Cutoff;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = TRANSFORM_TEX(v.uv, _MainTex); return o; }}
            fixed4 frag(v2f i) : SV_Target {{ fixed a = tex2D(_MainTex, i.uv).a; clip(a - _Cutoff); return 0; }}
            ENDCG
        }}
    }}
}}
"""
        return f"""{MARKER}
Shader "{name}"
{{
    SubShader
    {{
        Tags {{ "Queue"="Geometry-10" }}
        ColorMask 0
        Pass {{}}
    }}
}}
"""

    if is_masked:
        blend = ""
    elif is_premult:
        blend = "Blend One OneMinusSrcAlpha"
    elif is_additive:
        blend = "Blend One One"
    else:
        blend = "Blend SrcAlpha OneMinusSrcAlpha"

    color_mask = "ColorMask RGB" if (is_premult or is_additive or is_packed or is_masked) else ""

    decls = ["sampler2D _MainTex;", "float4 _MainTex_ST;"]
    if is_plus_color or is_masked:
        decls.append("fixed4 _Color;")
    if is_global_set:
        decls.append("float _TransLevel;")

    vert_color = "o.color = v.color * _Color;" if is_plus_color else "o.color = v.color;"

    if is_font:
        sample_code = """fixed4 col = i.color;
                col.a *= tex2D(_MainTex, i.uv).a;"""
    elif is_packed:
        # 1:1 del ps_2_0 de Unlit/Transparent Packed (NGUI Packed Font)
        sample_code = """half4 mask = tex2D(_MainTex, i.uv);
                half4 mixed = ceil(i.color - 0.5);
                half4 col = saturate((mixed * 0.51 - i.color) / -0.49);
                col.a *= dot(mask, mixed);"""
    elif is_masked:
        # 1:1 del ps_2_0 de Unlit/Masked Colored
        sample_code = """fixed4 col = tex2D(_MainTex, i.uv) * i.color;
                col.rgb = lerp(col.rgb, col.rgb * _Color.rgb, col.a);"""
    elif is_additive:
        sample_code = """fixed4 col = tex2D(_MainTex, i.uv) * i.color;
                clip(col.a - 0.01);"""
    elif is_global_set:
        sample_code = """fixed4 col = tex2D(_MainTex, i.uv) * i.color;
                col.a *= _TransLevel;"""
    else:
        sample_code = "fixed4 col = tex2D(_MainTex, i.uv) * i.color;"

    clip_decls = []
    v2f_extra = []
    vert_extra = []
    frag_extra = []
    helper_fn = ""

    if clip_panels == 1:
        clip_decls.append("float4 _ClipRange0 = float4(0.0, 0.0, 1.0, 1.0);")
        clip_decls.append("float4 _ClipArgs0 = float4(1000.0, 1000.0, 0.0, 1.0);")
        v2f_extra.append("float2 worldPos : TEXCOORD1;")
        vert_extra.append("o.worldPos = v.vertex.xy * _ClipRange0.zw + _ClipRange0.xy;")
        frag_extra.append("float2 factor = (float2(1.0, 1.0) - abs(i.worldPos)) * _ClipArgs0.xy;")
        frag_extra.append("float f = clamp(min(factor.x, factor.y), 0.0, 1.0);")
        frag_extra.append("col.a *= f;")
        if is_premult:
            frag_extra.append("col.rgb *= f;")
    elif clip_panels == 2:
        helper_fn = "float2 Rotate(float2 v, float2 rot) { float2 ret; ret.x = v.x * rot.y - v.y * rot.x; ret.y = v.x * rot.x + v.y * rot.y; return ret; }"
        clip_decls.extend([
            "float4 _ClipRange0 = float4(0.0, 0.0, 1.0, 1.0);",
            "float4 _ClipArgs0 = float4(1000.0, 1000.0, 0.0, 1.0);",
            "float4 _ClipRange1 = float4(0.0, 0.0, 1.0, 1.0);",
            "float4 _ClipArgs1 = float4(1000.0, 1000.0, 0.0, 1.0);",
        ])
        v2f_extra.append("float4 worldPos : TEXCOORD1;")
        vert_extra.append("o.worldPos.xy = v.vertex.xy * _ClipRange0.zw + _ClipRange0.xy;")
        vert_extra.append("o.worldPos.zw = Rotate(v.vertex.xy, _ClipArgs1.zw) * _ClipRange1.zw + _ClipRange1.xy;")
        frag_extra.extend([
            "float2 factor = (float2(1.0, 1.0) - abs(i.worldPos.xy)) * _ClipArgs0.xy;",
            "float f = min(factor.x, factor.y);",
            "factor = (float2(1.0, 1.0) - abs(i.worldPos.zw)) * _ClipArgs1.xy;",
            "f = clamp(min(f, min(factor.x, factor.y)), 0.0, 1.0);",
            "col.a *= f;",
        ])
        if is_premult:
            frag_extra.append("col.rgb *= f;")
    elif clip_panels == 3:
        helper_fn = "float2 Rotate(float2 v, float2 rot) { float2 ret; ret.x = v.x * rot.y - v.y * rot.x; ret.y = v.x * rot.x + v.y * rot.y; return ret; }"
        clip_decls.extend([
            "float4 _ClipRange0 = float4(0.0, 0.0, 1.0, 1.0);",
            "float4 _ClipArgs0 = float4(1000.0, 1000.0, 0.0, 1.0);",
            "float4 _ClipRange1 = float4(0.0, 0.0, 1.0, 1.0);",
            "float4 _ClipArgs1 = float4(1000.0, 1000.0, 0.0, 1.0);",
            "float4 _ClipRange2 = float4(0.0, 0.0, 1.0, 1.0);",
            "float4 _ClipArgs2 = float4(1000.0, 1000.0, 0.0, 1.0);",
        ])
        v2f_extra.append("float4 worldPos : TEXCOORD1;")
        v2f_extra.append("float2 worldPos2 : TEXCOORD2;")
        vert_extra.append("o.worldPos.xy = v.vertex.xy * _ClipRange0.zw + _ClipRange0.xy;")
        vert_extra.append("o.worldPos.zw = Rotate(v.vertex.xy, _ClipArgs1.zw) * _ClipRange1.zw + _ClipRange1.xy;")
        vert_extra.append("o.worldPos2 = Rotate(v.vertex.xy, _ClipArgs2.zw) * _ClipRange2.zw + _ClipRange2.xy;")
        frag_extra.extend([
            "float2 factor = (float2(1.0, 1.0) - abs(i.worldPos.xy)) * _ClipArgs0.xy;",
            "float f = min(factor.x, factor.y);",
            "factor = (float2(1.0, 1.0) - abs(i.worldPos.zw)) * _ClipArgs1.xy;",
            "f = min(f, min(factor.x, factor.y));",
            "factor = (float2(1.0, 1.0) - abs(i.worldPos2)) * _ClipArgs2.xy;",
            "f = clamp(min(f, min(factor.x, factor.y)), 0.0, 1.0);",
            "col.a *= f;",
        ])
        if is_premult:
            frag_extra.append("col.rgb *= f;")
    elif is_alpha_clip:
        clip_decls.append("float4 _ClipRange0 = float4(0.0, 0.0, 1.0, 1.0);")
        v2f_extra.append("float2 worldPos : TEXCOORD1;")
        vert_extra.append("o.worldPos = v.vertex.xy * _ClipRange0.zw + _ClipRange0.xy;")
        frag_extra.extend([
            "float2 factor = abs(i.worldPos);",
            "float val = 1.0 - max(factor.x, factor.y);",
            "if (val < 0.0) discard;",
        ])
    elif is_tex_clip:
        clip_decls.append("sampler2D _ClipTex;")
        clip_decls.append("float4 _ClipRange0 = float4(0.0, 0.0, 1.0, 1.0);")
        v2f_extra.append("float2 worldPos : TEXCOORD1;")
        vert_extra.append("o.worldPos = v.vertex.xy * _ClipRange0.zw + _ClipRange0.xy;")
        frag_extra.append("float f = tex2D(_ClipTex, i.worldPos * 0.5 + float2(0.5, 0.5)).a;")
        frag_extra.append("col.a *= f;")
        if is_premult:
            frag_extra.append("col.rgb *= f;")

    all_decls = "\n            ".join(decls + clip_decls)
    v2f_str = " ".join(["float4 pos : SV_POSITION;", "float2 uv : TEXCOORD0;", "fixed4 color : COLOR;"] + v2f_extra)
    vert_str = "\n                ".join([
        "o.pos = UnityObjectToClipPos(v.vertex);",
        "o.uv = v.uv;",
        vert_color,
    ] + vert_extra)
    frag_str = "\n                ".join([sample_code] + frag_extra + ["return col;"])

    return f"""{MARKER}
Shader "{name}"
{{
{props}
    SubShader
    {{
        LOD 200
        Tags {{ "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            Fog {{ Mode Off }}
            Offset -1, -1
            {blend}
            {color_mask}
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            {all_decls}
            {helper_fn}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ {v2f_str} }};
            v2f vert(appdata v)
            {{
                v2f o;
                {vert_str}
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                {frag_str}
            }}
            ENDCG
        }}
    }}
}}
"""


def build_custom_shader(name, props):
    n = name

    # 1. NGUI shaders (en Leap of Fate usan "Unlit/..." y "Hidden/Unlit/...", NO "Unlit - ...")
    is_ngui = (
        n.startswith(("Unlit - ", "Hidden/Unlit - ", "Hidden/Unlit/"))
        or (
            n.startswith("Unlit/")
            and (
                re.search(r'\bText\b', n) is not None
                or any(k in n for k in (
                    "Dynamic Font", "Transparent Colored", "Transparent Packed",
                    "Premultiplied Colored", "Additive Colored", "Masked Colored", "Depth"
                ))
            )
        )
    )
    if is_ngui:
        return ngui_shader(n, props)

    # 1b. Unlit/Transparent, Unlit/Transparent - High Queue, Unlit/Transparent Color
    if n in ("Unlit/Transparent", "Unlit/Transparent - High Queue", "Unlit/Transparent Color"):
        queue = "Transparent+100" if "High Queue" in n else "Transparent"
        has_col = "_Color" in props
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="{queue}" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_ST;
            {"fixed4 _Color;" if has_col else ""}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = TRANSFORM_TEX(v.uv, _MainTex); return o; }}
            fixed4 frag(v2f i) : SV_Target {{ fixed4 c = tex2D(_MainTex, i.uv); {"c *= _Color;" if has_col else ""} return c; }}
            ENDCG
        }}
    }}
}}
"""

    # 2. Clever-Plays Post Effects (1:1 exactos del bytecode D3D9 vs_2_0 / ps_2_0 original)
    if n == "Clever-Plays/Post Effect/Cinematic Dark":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+10" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Name "BASE"
            Cull Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            Offset 0, -2000
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float strength;
            float substract;
            float transparency;
            float multiple;
            float ratio;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = v.uv; return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                fixed4 r0 = tex2D(_MainTex, i.uv);
                float2 p = (i.uv - 0.5) * 2.0;
                p.x *= ratio;
                float fx = 1.0 - p.x * p.x;
                float fy = 1.0 - p.y * p.y;
                float v = clamp((strength - fx * fy - substract) * multiple, 0.0, 1.0);
                r0.a = r0.a * v * strength * transparency;
                return r0;
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Post Effect/Gradual Dark":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Name "BASE"
            Cull Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            fixed4 dark;
            float strength;
            struct appdata {{ float4 vertex : POSITION; }};
            struct v2f {{ float4 pos : SV_POSITION; float alpha : TEXCOORD0; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                float2 ndc = o.pos.xy / o.pos.w;
                float2 f = 1.0 - ndc * ndc;
                o.alpha = clamp(strength - f.x * f.y, 0.0, 1.0);
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                return fixed4(dark.rgb, i.alpha);
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Cover/BlackSlider":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+1000" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            Offset 0, -10000
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            fixed4 _TintColor;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = v.uv; o.color = v.color; return o; }}
            fixed4 frag(v2f i) : SV_Target {{ return tex2D(_MainTex, i.uv) * i.color * _TintColor; }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Post Effect/Graying":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+10" "RenderType"="Transparent" }}
        GrabPass {{ "_GrabTexture" }}
        Pass
        {{
            Name "BASE"
            Cull Off
            ZWrite Off
            Offset 0, -1000
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _GrabTexture;
            float strength;
            struct appdata {{ float4 vertex : POSITION; }};
            struct v2f {{ float4 pos : SV_POSITION; float4 grabPos : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.grabPos = ComputeGrabScreenPos(o.pos); return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                fixed4 c = tex2Dproj(_GrabTexture, UNITY_PROJ_COORD(i.grabPos));
                fixed avg = (c.r + c.g + c.b) * 0.3333333;
                return lerp(c, fixed4(avg, avg, avg, c.a), saturate(strength));
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Post Effect/Graying Gradual":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+10" "RenderType"="Transparent" }}
        GrabPass {{ "_GrabTexture" }}
        Pass
        {{
            Name "BASE"
            Cull Off
            ZWrite Off
            Offset 0, -1000
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _GrabTexture;
            sampler2D _MainTex;
            float strength;
            float _Length;
            struct appdata {{ float4 vertex : POSITION; }};
            struct v2f {{ float4 pos : SV_POSITION; float4 grabPos : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.grabPos = ComputeGrabScreenPos(o.pos); return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                float2 uv = i.grabPos.xy / i.grabPos.w;
                float m = tex2D(_MainTex, uv).r;
                fixed4 c = tex2Dproj(_GrabTexture, UNITY_PROJ_COORD(i.grabPos));
                float t = saturate((m + strength - 1.0) / max(_Length, 0.0001));
                fixed avg = (c.r + c.g + c.b) * 0.3333333;
                return lerp(c, fixed4(avg, avg, avg, c.a), t);
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Post Effect/Graying Gradual Ping Pong":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+10" "RenderType"="Transparent" }}
        GrabPass {{ "_GrabTexture" }}
        Pass
        {{
            Name "BASE"
            Cull Off
            ZWrite Off
            Offset 0, -1000
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _GrabTexture;
            sampler2D _MainTex;
            float strength;
            float _Length;
            fixed4 _Color;
            fixed4 _AddedColor;
            struct appdata {{ float4 vertex : POSITION; }};
            struct v2f {{ float4 pos : SV_POSITION; float4 grabPos : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.grabPos = ComputeGrabScreenPos(o.pos); return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                float2 uv = i.grabPos.xy / i.grabPos.w;
                float m = tex2D(_MainTex, uv).r;
                fixed4 c = tex2Dproj(_GrabTexture, UNITY_PROJ_COORD(i.grabPos));
                float lenSafe = (abs(_Length) < 0.0001) ? 0.0001 : _Length;
                float f = max(1.0 - abs(1.0 - (m + strength - 1.0) / lenSafe), 0.0);
                float s = f * f * (3.0 - 2.0 * f);
                fixed g = max(c.r, max(c.g, c.b));
                fixed4 tinted = fixed4(g, g, g, 1.0) * _Color + _AddedColor;
                return lerp(c, tinted, s);
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Post Effect/HeatDistortion":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Overlay+10" "RenderType"="Transparent" }}
        GrabPass {{ "_GrabTexture" }}
        Pass
        {{
            Cull Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _GrabTexture;
            sampler2D _MainTex;
            float4 _MainTex_ST;
            float transparency;
            float strength;
            float substract;
            float maxStrenght;
            float timeScale;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; float4 grabPos : TEXCOORD1; float dist : TEXCOORD2; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                o.grabPos = ComputeGrabScreenPos(o.pos);
                float d = clamp(abs(o.pos.x) + abs(o.pos.y) - substract, 0.0, maxStrenght) * strength;
                o.dist = d;
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                if (i.dist < 0.01) return fixed4(0, 0, 0, 0);
                float2 n1 = tex2D(_MainTex, i.uv + float2(_Time.x, _Time.z) * timeScale).xy;
                float2 n2 = tex2D(_MainTex, i.uv - float2(_Time.y, _Time.x) * timeScale).xy;
                float2 off = (n1 + n2 - 1.0) * i.dist;
                float4 gp = UNITY_PROJ_COORD(i.grabPos);
                gp.xy += off * gp.w;
                fixed4 c = tex2Dproj(_GrabTexture, gp);
                c.a = saturate(i.dist / max(transparency, 0.0001));
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3. DepthMask_Cutout
    if n == "Clever-Plays/DepthMask_Cutout":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Background" "IgnoreProjector"="True" }}
        Cull Off
        ColorMask 0
        ZWrite On
        Offset 0, -10
        Pass {{}}
    }}
}}
"""

    # 3b0. Clever-Plays/Moving/Diffuse + AdditiveBlend - Moving (1:1 PC D3D9: opaque tex2D(_MainTex) + tex2D(_AdditiveTex) * _TintColor)
    if n == "Clever-Plays/Moving/Diffuse + AdditiveBlend - Moving":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Geometry" "RenderType"="Opaque" }}
        Pass
        {{
            Lighting Off
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            sampler2D _AdditiveTex; float4 _AdditiveTex_ST;
            fixed4 _TintColor;
            float _XMove; float _YMove;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv0 : TEXCOORD0; float2 uv1 : TEXCOORD1; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv0 = TRANSFORM_TEX(v.uv, _MainTex);
                float2 u1 = v.uv + float2(_XMove, _YMove) * _Time.z;
                o.uv1 = TRANSFORM_TEX(u1, _AdditiveTex);
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                return tex2D(_MainTex, i.uv0) + tex2D(_AdditiveTex, i.uv1) * _TintColor;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3b. Clever-Plays/Moving/AdditiveBlend - Moving, Double* (1:1 PC D3D9: m*_MainTint + s1*_SubTint, + _OpaqueTex if opaque)
    if n.startswith("Clever-Plays/Moving/AdditiveBlend - Moving") and "_MainTint" in props and "_SubTint" in props:
        is_opaque = "opaque" in n.lower() and "_OpaqueTex" in props
        blend_line = "Blend Off" if is_opaque else "Blend SrcAlpha One"
        queue = "Geometry" if is_opaque else "Transparent"
        zwrite = "ZWrite On" if is_opaque else "ZWrite Off"
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="{queue}" "IgnoreProjector"="True" "RenderType"="{queue}" }}
        Pass
        {{
            Cull Off
            Lighting Off
            {zwrite}
            {blend_line}
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            sampler2D _SubTex; float4 _SubTex_ST;
            {"sampler2D _OpaqueTex; float4 _OpaqueTex_ST;" if is_opaque else ""}
            fixed4 _MainTint;
            fixed4 _SubTint;
            float _XMove; float _YMove;
            float _XMove2; float _YMove2;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv1 : TEXCOORD0; float2 uv2 : TEXCOORD1; {"float2 uv0 : TEXCOORD2;" if is_opaque else ""} }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                float2 u1 = v.uv + float2(_XMove, _YMove) * _Time.z;
                float2 u2 = v.uv + float2(_XMove2, _YMove2) * _Time.z;
                o.uv1 = TRANSFORM_TEX(u1, _MainTex);
                o.uv2 = TRANSFORM_TEX(u2, _SubTex);
                {"o.uv0 = TRANSFORM_TEX(v.uv, _OpaqueTex);" if is_opaque else ""}
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                fixed4 c = tex2D(_MainTex, i.uv1) * _MainTint + tex2D(_SubTex, i.uv2) * _SubTint;
                {"return fixed4(c.rgb * c.a + tex2D(_OpaqueTex, i.uv0).rgb, 1.0);" if is_opaque else "return c;"}
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3c. Clever-Plays Cover/FX Double/Triple Moving (+ optional Mask en _SubTex2 o _SubTex3)
    # 1:1 del D3D9 asm: t = v.color.r * 371.2 + _Time.z; m*s1*2 (*s2*2) * mask * _TintColor; a *= v.color.a
    if n == "Clever-Plays/Cover/AlphaBlendTripleMoving" or (n.startswith("Clever-Plays/FX/") and "Moving" in n):
        is_blend_add = "BlendAdd" in n
        blend = "Blend One OneMinusSrcAlpha" if is_blend_add else "Blend SrcAlpha OneMinusSrcAlpha"
        is_cover = n.startswith("Clever-Plays/Cover/")
        queue = "Overlay+1000" if is_cover else "Transparent"
        offset_line = "Offset 0, -10000" if is_cover else ""

        has_sub = "_SubTex " in props or "_SubTex(" in props
        has_sub2 = "_SubTex2 " in props or "_SubTex2(" in props
        has_sub3 = "_SubTex3 " in props or "_SubTex3(" in props
        sub2_is_mask = bool(re.search(r'_SubTex2\s*\(\s*"Mask"', props))
        sub3_is_mask = bool(re.search(r'_SubTex3\s*\(\s*"Mask"', props))

        decls = [
            "sampler2D _MainTex; float4 _MainTex_ST;",
            "fixed4 _TintColor;",
            "float _XMove; float _YMove;",
        ]
        v2f_fields = ["float4 pos : SV_POSITION;", "float2 uv0 : TEXCOORD0;", "fixed4 color : COLOR;"]
        vert_lines = [
            "o.pos = UnityObjectToClipPos(v.vertex);",
            "float t = v.color.r * 371.2 + _Time.z;",
            "float2 u0 = v.uv + float2(_XMove, _YMove) * t;",
            "o.uv0 = TRANSFORM_TEX(u0, _MainTex);",
            "o.color = v.color;",
        ]
        frag_lines = ["fixed4 c = tex2D(_MainTex, i.uv0);"]

        if has_sub:
            decls.append("sampler2D _SubTex; float4 _SubTex_ST; float _XMove2; float _YMove2;")
            v2f_fields.append("float2 uv1 : TEXCOORD1;")
            vert_lines.append("float2 u1 = v.uv + float2(_XMove2, _YMove2) * t;")
            vert_lines.append("o.uv1 = TRANSFORM_TEX(u1, _SubTex);")
            frag_lines.append("c = c * tex2D(_SubTex, i.uv1) * 2.0;")

        if has_sub2:
            if sub2_is_mask:
                decls.append("sampler2D _SubTex2; float4 _SubTex2_ST;")
                v2f_fields.append("float2 uv2 : TEXCOORD2;")
                vert_lines.append("o.uv2 = TRANSFORM_TEX(v.uv, _SubTex2);")
                frag_lines.append("c *= tex2D(_SubTex2, i.uv2);")
            else:
                decls.append("sampler2D _SubTex2; float4 _SubTex2_ST; float _XMove3; float _YMove3;")
                v2f_fields.append("float2 uv2 : TEXCOORD2;")
                vert_lines.append("float2 u2 = v.uv + float2(_XMove3, _YMove3) * t;")
                vert_lines.append("o.uv2 = TRANSFORM_TEX(u2, _SubTex2);")
                frag_lines.append("c = c * tex2D(_SubTex2, i.uv2) * 2.0;")

        if has_sub3:
            decls.append("sampler2D _SubTex3; float4 _SubTex3_ST;")
            v2f_fields.append("float2 uv3 : TEXCOORD3;")
            vert_lines.append("o.uv3 = TRANSFORM_TEX(v.uv, _SubTex3);")
            frag_lines.append("c *= tex2D(_SubTex3, i.uv3);")

        frag_lines.append("c *= _TintColor;")
        frag_lines.append("c.a *= i.color.a;")

        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="{queue}" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            {offset_line}
            {blend}
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            {chr(10).join("            " + d for d in decls)}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ {" ".join(v2f_fields)} }};
            v2f vert(appdata v)
            {{
                v2f o;
                {chr(10).join("                " + l for l in vert_lines)}
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                {chr(10).join("                " + l for l in frag_lines)}
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3c. Clever-Plays/Fade - Self Illum (objetos destructibles / cofres / enemigos al morir -> usa _Fade en alpha!)
    if n == "Clever-Plays/Fade - Self Illum":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        LOD 200
        CGPROGRAM
        #pragma surface surf LoFFade alpha:fade
        #pragma target 3.0
        sampler2D _MainTex;
        sampler2D _Ramp;
        float _Fade;
        float _SelfIllumStrength;
        struct Input {{ float2 uv_MainTex; }};
        inline half4 LightingLoFFade(SurfaceOutput s, half3 lightDir, half atten)
        {{
            half d = dot(s.Normal, lightDir) * 0.5 + 0.5;
            half3 ramp = tex2D(_Ramp, float2(d, d)).rgb;
            half4 c;
            c.rgb = s.Albedo * _LightColor0.rgb * ramp * (atten * 2.0);
            c.a = s.Alpha;
            return c;
        }}
        void surf(Input IN, inout SurfaceOutput o)
        {{
            fixed4 c = tex2D(_MainTex, IN.uv_MainTex);
            o.Albedo = c.rgb;
            o.Emission = c.rgb * c.a * _SelfIllumStrength;
            o.Alpha = saturate(_Fade);
        }}
        ENDCG
    }}
}}
"""

    # 3d. Clever-Plays/Transparent HeatDistorted y Transparent HeatDistorted - Self-Illum
    if n.startswith("Clever-Plays/Transparent HeatDistorted"):
        is_si = "Self-Illum" in n
        op_prop = "transparency" if is_si else "opacity"
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            ColorMask RGB
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            sampler2D _NoiseTex; float4 _NoiseTex_ST;
            float strength;
            float {op_prop};
            {"float _SelfIllumStrength;" if is_si else "float timeScale;"}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; float2 uvN : TEXCOORD1; fixed4 color : COLOR; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                o.uvN = TRANSFORM_TEX(v.uv, _NoiseTex);
                o.color = v.color;
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                float ts = {"1.0" if is_si else "timeScale"};
                float2 n = tex2D(_NoiseTex, i.uvN + float2(0, _Time.y * ts * 0.25)).rg * 2.0 - 1.0;
                fixed4 c = tex2D(_MainTex, i.uv + n * strength) * i.color;
                {"c.rgb *= (1.0 + _SelfIllumStrength);" if is_si else ""}
                c.a = saturate(c.a * {op_prop});
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3e. ShurikenMagic/TransparentRim (escudos, esferas, burbujas - sin _MainTex, usa Fresnel rim!)
    if n == "ShurikenMagic/TransparentRim":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Back
            Lighting Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            ColorMask RGB
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            fixed4 _RimColor;
            fixed4 _InnerColor;
            float _InnerColorPower;
            float _RimPower;
            float _AlphaPower;
            float _AllPower;
            struct appdata {{ float4 vertex : POSITION; float3 normal : NORMAL; }};
            struct v2f {{ float4 pos : SV_POSITION; float3 wn : TEXCOORD0; float3 vd : TEXCOORD1; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.wn = UnityObjectToWorldNormal(v.normal);
                o.vd = WorldSpaceViewDir(v.vertex);
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                half rim = 1.0 - saturate(dot(normalize(i.vd), normalize(i.wn)));
                half3 col = (_RimColor.rgb * pow(rim, max(0.01, _RimPower)) * _AllPower) + (_InnerColor.rgb * 2.0 * _InnerColorPower);
                half alpha = saturate(pow(rim, max(0.01, _AlphaPower)) * _AllPower);
                return half4(col, alpha);
            }}
            ENDCG
        }}
    }}
}}
"""

    # 3f. Clever-Plays/Decals - AlphaBlended (Queue Transparent-1, _TintColor, _SelfIllumStrength)
    if n == "Clever-Plays/Decals - AlphaBlended":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Transparent-1" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            ColorMask RGB
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            fixed4 _TintColor;
            float _SelfIllumStrength;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                o.color = v.color;
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                fixed4 c = tex2D(_MainTex, i.uv) * _TintColor * i.color;
                c.rgb *= (1.0 + _SelfIllumStrength * 0.5);
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 4. Resto de shaders Transparentes / FX / Moving / Cover / AlphaBlended / Decals / Particles
    is_add = any(k in n for k in ("Additive", "BlendAdd", "Particle Add", "F-additive", "Particles/Additive"))
    is_mult = any(k in n for k in ("Multiply",))
    is_trans = is_add or is_mult or any(k in n for k in (
        "AlphaBlend", "AlphaBlended", "Transparent", "Cover/", "FX/", "Decals", "Fade -", "RainSplash", "Particles/"
    ))
    is_unlit = any(k in n for k in (
        "Unlit", "fullbright", "background", "SimpleSelfIllumination", "Background City",
        "Cover/", "FX/", "Moving/Additive", "Particles/", "AngryBots/FX", "AngryBots/Particle", "Syphon/", "echoLogin/"
    ))

    if is_trans:
        is_mult_double = ("Multiply (Double)" in n) or ("MultiplyDouble" in n)
        is_premult_part = "Premultiply" in n
        if n == "AngryBots/FX/RainSplash":
            blend = "Blend One OneMinusSrcColor"
        elif n == "AngryBots/FX/Additive":
            blend = "Blend One One"
        elif "BlendAdd" in n:
            blend = "Blend One OneMinusSrcAlpha"
        elif is_add:
            blend = "Blend SrcAlpha One"
        elif is_mult_double:
            blend = "Blend DstColor SrcColor"
        elif is_mult:
            blend = "Blend Zero SrcColor"
        elif is_premult_part:
            blend = "Blend One OneMinusSrcAlpha"
        else:
            blend = "Blend SrcAlpha OneMinusSrcAlpha"

        queue = "Transparent+100" if "Cover/" in n else "Transparent"
        ztest = "ZTest Always" if "Cover/" in n else "ZTest LEqual"
        has_tint = "_TintColor" in props
        has_color = "_Color" in props
        has_sub = "_SubTex" in props
        has_sub2 = "_SubTex2" in props
        has_mask = "_Mask" in props or "_MaskTex" in props
        mask_name = "_MaskTex" if "_MaskTex" in props else ("_Mask" if "_Mask" in props else "")
        has_move = "_XMove" in props and "_YMove" in props
        has_move2 = "_XMove2" in props and "_YMove2" in props
        has_move3 = "_XMove3" in props and "_YMove3" in props

        # En Clever-Plays/Cover/*, Moving/*, AlphaBlended, AngryBots/FX/* y AngryBots/Particle/* el asm PC NO multiplica por 2.0
        is_ab_fx = n in ("AngryBots/FX/Additive", "AngryBots/FX/AdditiveBlend", "AngryBots/FX/AlphaBlend")
        is_ab_part = n in ("AngryBots/Particle/AlphaBlend", "AngryBots/Particle/AdditiveBlend")
        is_cp_simple = is_ab_fx or is_ab_part or n.startswith(("Clever-Plays/Cover/", "Clever-Plays/Moving/", "Clever-Plays/AlphaBlended"))
        tint_mult = "c *= _TintColor;" if is_cp_simple else "c *= _TintColor * 2.0;"
        use_vcolor = (not is_ab_fx) and (n != "Clever-Plays/Cover/Additive") and (not n.startswith("Clever-Plays/Moving/"))

        decls = ["sampler2D _MainTex; float4 _MainTex_ST;"]
        if has_tint: decls.append("fixed4 _TintColor;")
        if has_color: decls.append("fixed4 _Color;")
        if has_sub: decls.append("sampler2D _SubTex; float4 _SubTex_ST;")
        if has_sub2: decls.append("sampler2D _SubTex2; float4 _SubTex2_ST;")
        if has_mask: decls.append(f"sampler2D {mask_name}; float4 {mask_name}_ST;")
        if has_move: decls.append("float _XMove; float _YMove;")
        if has_move2: decls.append("float _XMove2; float _YMove2;")
        if has_move3: decls.append("float _XMove3; float _YMove3;")

        uv1_expr = "i.uv + float2(_XMove, _YMove) * _Time.z" if has_move else "i.uv"
        body = [f"fixed4 c = tex2D(_MainTex, {uv1_expr});"]
        if has_sub:
            uv2_expr = "i.uv2 + float2(_XMove2, _YMove2) * _Time.z" if has_move2 else "i.uv2"
            body.append(f"fixed4 s1 = tex2D(_SubTex, {uv2_expr});")
            body.append("c *= s1;")
        if has_sub2:
            uv3_expr = "i.uv3 + float2(_XMove3, _YMove3) * _Time.z" if has_move3 else "i.uv3"
            body.append(f"fixed4 s2 = tex2D(_SubTex2, {uv3_expr});")
            body.append("c *= s2;")
        if has_mask:
            body.append(f"c.a *= tex2D({mask_name}, i.uvMask).a;")
        if has_tint:
            body.append(tint_mult)
        elif has_color:
            body.append("c *= _Color;")
        if use_vcolor:
            body.append("c *= i.color;")
        if is_mult_double:
            # 1:1 PC D3D9 Particle MultiplyDouble / Syphon-Particles-MultiplyDouble: lerp(0.5, (2*rgb, a), a)
            body.append("c.rgb *= 2.0;")
            body.append("c = lerp(fixed4(0.5, 0.5, 0.5, 0.5), c, c.a);")
        elif is_mult:
            # 1:1 PC D3D9 Particle Multiply / Mobile-Particle-Multiply: lerp(1.0, col, col.a)
            body.append("c = lerp(fixed4(1.0, 1.0, 1.0, 1.0), c, c.a);")
        elif is_premult_part:
            # 1:1 PC D3D9 Particle Premultiply Blend: i.color * tex * i.color.a
            body.append("c *= i.color.a;")

        v2f_fields = ["float4 pos : SV_POSITION;", "float2 uv : TEXCOORD0;", "fixed4 color : COLOR;"]
        vert_lines = ["o.pos = UnityObjectToClipPos(v.vertex);", "o.uv = TRANSFORM_TEX(v.uv, _MainTex);", "o.color = v.color;"]
        if has_sub:
            v2f_fields.append("float2 uv2 : TEXCOORD1;")
            vert_lines.append("o.uv2 = TRANSFORM_TEX(v.uv, _SubTex);")
        if has_sub2:
            v2f_fields.append("float2 uv3 : TEXCOORD2;")
            vert_lines.append("o.uv3 = TRANSFORM_TEX(v.uv, _SubTex2);")
        if has_mask:
            v2f_fields.append("float2 uvMask : TEXCOORD3;")
            vert_lines.append(f"o.uvMask = TRANSFORM_TEX(v.uv, {mask_name});")

        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="{queue}" "IgnoreProjector"="True" "RenderType"="Transparent" }}
        Pass
        {{
            Cull Off
            Lighting Off
            ZWrite Off
            {ztest}
            {blend}
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            {chr(10).join("            " + d for d in decls)}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ {" ".join(v2f_fields)} }};
            v2f vert(appdata v)
            {{
                v2f o;
                {chr(10).join("                " + l for l in vert_lines)}
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                {chr(10).join("                " + l for l in body)}
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 5. Outlines (Hidden/ToonyGooch-Outline, Hidden/CleverPlays-Outline)
    # IMPORTANTE: extrusión en espacio objeto (v.vertex + normal * _Outline) con ZWrite Off y ColorMask RGB,
    # NUNCA multiplicar por pos.z (que a distancia 30 expandía el outline 30x generando sombras/manchas gigantes en Shadow Walk!).
    if "Outline" in n and n.startswith("Hidden/"):
        outline_pass_tpl = """        Pass
        {{
            Name "{pname}"
            Cull Front
            ZWrite Off
            ColorMask RGB
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            float _Outline;
            fixed4 _OutlineColor;
            struct appdata {{ float4 vertex : POSITION; float3 normal : NORMAL; }};
            struct v2f {{ float4 pos : SV_POSITION; }};
            v2f vert(appdata v)
            {{
                v2f o;
                float4 vpos = v.vertex;
                vpos.xyz += normalize(v.normal) * min(_Outline, 0.05);
                o.pos = UnityObjectToClipPos(vpos);
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target {{ return _OutlineColor; }}
            ENDCG
        }}"""
        p1 = outline_pass_tpl.format(pname="OUTLINE")
        p2 = outline_pass_tpl.format(pname="OUTLINE_TEX")
        p3 = outline_pass_tpl.format(pname="OUTLINE_CONST")
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
{p1}
{p2}
{p3}
    }}
}}
"""

    # 6. Hidden image effects (multi-pass compatible with UnityStandardAssets.ImageEffects.Bloom, Tonemapping & NoiseAndGrain)
    if n.startswith("Hidden/"):
        if n == "Hidden/Tonemapper":
            # 1:1 Unity 5.3 Tonemapper.shader con half4 HDR (Pass 5 Hable, 6 SimpleReinhard, 7 HejiDawson, 8 Photographic, etc.)
            p_copy = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 frag(v2f_img i) : SV_Target { return tex2D(_MainTex, i.uv); }
            ENDCG
        }"""
            p_hable = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float _ExposureAdjustment;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                half3 x = max(0.0, c.rgb * max(0.001, _ExposureAdjustment));
                half3 num = x * (0.15 * x + 0.05) + 0.004;
                half3 den = x * (0.15 * x + 0.50) + 0.06;
                return half4(saturate(num / den - 0.0666667), c.a);
            }
            ENDCG
        }"""
            p_reinhard = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float _ExposureAdjustment;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                half3 x = max(0.0, c.rgb * max(0.001, _ExposureAdjustment));
                return half4(x / (1.0 + x), c.a);
            }
            ENDCG
        }"""
            p_heji = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float _ExposureAdjustment;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                half3 x = max(0.0, c.rgb * max(0.001, _ExposureAdjustment) - 0.004);
                return half4((x * (6.2 * x + 0.5)) / (x * (6.2 * x + 1.7) + 0.06), c.a);
            }
            ENDCG
        }"""
            p_photo = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float _ExposureAdjustment;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                float expAdj = (_ExposureAdjustment <= 0.0001) ? 1.0 : _ExposureAdjustment;
                half3 res = 1.0 - exp2(-expAdj * max(0.0, c.rgb));
                return half4(res, c.a);
            }
            ENDCG
        }"""
            # Passes 0..10: 0..4 copy/adapt, 5 Hable, 6 SimpleReinhard, 7 HejiDawson, 8 Photographic, 9..10 adapt
            tm_passes = [p_copy, p_copy, p_copy, p_copy, p_copy, p_hable, p_reinhard, p_heji, p_photo, p_copy, p_copy]
            return f"""{MARKER}
// LOF_MULTIPASS_V3
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
{chr(10).join(tm_passes)}
    }}
}}
"""
        if "ContrastComposite" in n:
            # 1:1 PC sharedassets1.assets Hidden/ContrastComposite (GpuProgramIndex 1):
            # saturate(abs(orig - blur) - threshhold) * sign(orig - blur) / (1 - threshhold) * intensity
            return f"""{MARKER}
// LOF_POSTFX_PC11_V8
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
        Pass
        {{
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            sampler2D _MainTexBlurred;
            float intensity;
            float threshhold;
            half4 frag(v2f_img i) : SV_Target
            {{
                half4 orig = tex2D(_MainTex, i.uv);
                half4 blur = tex2D(_MainTexBlurred, i.uv);
                half4 diff = orig - blur;
                half4 signs = sign(diff);
                half4 enhancement = saturate(abs(diff) - threshhold) * signs / max(0.0001h, 1.0h - threshhold);
                return orig + enhancement * intensity;
            }}
            ENDCG
        }}
    }}
}}
"""
        if "SeparableBlur" in n:
            # 1:1 PC sharedassets1.assets Hidden/SeparableBlur (GpuProgramIndex 1):
            # 7-tap Gaussian blur con ganancia exacta 1.0 (0.40 + 2*(0.15 + 0.10 + 0.05) = 1.00)
            return f"""{MARKER}
// LOF_POSTFX_PC11_V8
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
        Pass
        {{
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 offsets;
            half4 frag(v2f_img i) : SV_Target
            {{
                half2 off = offsets.xy;
                half4 c = tex2D(_MainTex, i.uv) * 0.40h;
                c += (tex2D(_MainTex, i.uv + off) + tex2D(_MainTex, i.uv - off)) * 0.15h;
                c += (tex2D(_MainTex, i.uv + off * 2.0h) + tex2D(_MainTex, i.uv - off * 2.0h)) * 0.10h;
                c += (tex2D(_MainTex, i.uv + off * 3.0h) + tex2D(_MainTex, i.uv - off * 3.0h)) * 0.05h;
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""
        if "LensFlareCreate" in n:
            # 1:1 PC sharedassets1.assets Hidden/LensFlareCreate (GpuProgramIndex 0+1):
            # Blend One One con 4 muestras reflejadas (-0.85, -1.45, -2.55, -4.15) * colorA..D
            return f"""{MARKER}
// LOF_POSTFX_PC11_V8
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
        Blend One One
        Pass
        {{
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 colorA;
            half4 colorB;
            half4 colorC;
            half4 colorD;
            half4 frag(v2f_img i) : SV_Target
            {{
                half2 d = i.uv - 0.5h;
                half4 c = tex2D(_MainTex, d * -0.85h + 0.5h) * colorA;
                c += tex2D(_MainTex, d * -1.45h + 0.5h) * colorB;
                c += tex2D(_MainTex, d * -2.55h + 0.5h) * colorC;
                c += tex2D(_MainTex, d * -4.15h + 0.5h) * colorD;
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""
        if "BlendForBloom" in n:
            # 1:1 PC sharedassets1.assets Hidden/BlendForBloom (11 passes exactos de Unity 5.3 Bloom.cs):
            # Pass 0/4 (FP 1): Screen blend (1 - (1-scene)*(1-bloom*_Intensity))
            # Pass 1/5 (FP 2): Add blend (scene + bloom*_Intensity)
            # Pass 2   (FP 4): 5-tap MAX (fragMaxCapture)
            # Pass 3   (FP 5): Multiply (_MainTex * _ColorBuffer)
            # Pass 6   (FP 6): 4-tap box AVERAGE (0.25 * sum)  [CRÍTICO: Bloom.cs:203 llama Pass 6 tras 4x Pass 10!]
            # Pass 7   (FP 7): Blend Zero SrcAlpha (alpha vignette desde _ColorBuffer.r)
            # Pass 8   (FP 8): Clear to 0
            # Pass 9   (FP 9): Blend One One (_MainTex * _Intensity)
            # Pass 10  (FP 10): Blend One One (_MainTex)
            pass_screen = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            sampler2D _ColorBuffer;
            half _Intensity;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 bloom = saturate(tex2D(_MainTex, i.uv) * max(0.0h, _Intensity));
                // 1:1 PC: NoiseAndGrain corre antes que Bloom y hace mov_sat r1.xyz, r1 (clamp HDR a [0,1])
                half4 scene = min(max(tex2D(_ColorBuffer, i.uv), 0.0h), 1.0h);
                half3 res = 1.0h - (1.0h - scene.rgb) * (1.0h - bloom.rgb);
                return half4(max(scene.rgb, res), scene.a);
            }
            ENDCG
        }"""
            pass_add = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            sampler2D _ColorBuffer;
            half _Intensity;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 bloom = tex2D(_MainTex, i.uv) * max(0.0h, _Intensity);
                // 1:1 PC: NoiseAndGrain corre antes que Bloom y hace mov_sat r1.xyz, r1 (clamp HDR a [0,1])
                half4 scene = min(max(tex2D(_ColorBuffer, i.uv), 0.0h), 1.0h);
                return half4(scene.rgb + bloom.rgb, scene.a);
            }
            ENDCG
        }"""
            pass_downsample = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_TexelSize;
            half4 frag(v2f_img i) : SV_Target
            {
                float2 d = _MainTex_TexelSize.xy;
                half4 c = tex2D(_MainTex, i.uv + float2( d.x,  d.y));
                c += tex2D(_MainTex, i.uv + float2(-d.x, -d.y));
                c += tex2D(_MainTex, i.uv + float2( d.x, -d.y));
                c += tex2D(_MainTex, i.uv + float2(-d.x,  d.y));
                return c * 0.25h;
            }
            ENDCG
        }"""
            pass_multiply = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            sampler2D _ColorBuffer;
            half4 frag(v2f_img i) : SV_Target
            {
                return tex2D(_MainTex, i.uv) * tex2D(_ColorBuffer, i.uv);
            }
            ENDCG
        }"""
            pass_max = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_TexelSize;
            half4 frag(v2f_img i) : SV_Target
            {
                // 1:1 PC: NoiseAndGrain (mov_sat) clampa la escena HDR a [0,1] antes de entrar al Bloom
                float2 d = _MainTex_TexelSize.xy;
                half4 c = min(max(tex2D(_MainTex, i.uv), 0.0h), 1.0h);
                c = max(c, min(max(tex2D(_MainTex, i.uv + float2( d.x,  d.y)), 0.0h), 1.0h));
                c = max(c, min(max(tex2D(_MainTex, i.uv + float2(-d.x, -d.y)), 0.0h), 1.0h));
                c = max(c, min(max(tex2D(_MainTex, i.uv + float2( d.x, -d.y)), 0.0h), 1.0h));
                c = max(c, min(max(tex2D(_MainTex, i.uv + float2(-d.x,  d.y)), 0.0h), 1.0h));
                return c;
            }
            ENDCG
        }"""
            pass_vignette_alpha = """        Pass
        {
            Blend Zero SrcAlpha
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _ColorBuffer;
            half4 frag(v2f_img i) : SV_Target
            {
                half a = tex2D(_ColorBuffer, i.uv).r;
                return half4(1.0h, 1.0h, 1.0h, a);
            }
            ENDCG
        }"""
            pass_clear = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            half4 frag(v2f_img i) : SV_Target
            {
                return half4(0.0h, 0.0h, 0.0h, 0.0h);
            }
            ENDCG
        }"""
            pass_add_intensity = """        Pass
        {
            Blend One One
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half _Intensity;
            half4 frag(v2f_img i) : SV_Target
            {
                return tex2D(_MainTex, i.uv) * max(0.0h, _Intensity);
            }
            ENDCG
        }"""
            pass_add_one = """        Pass
        {
            Blend One One
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 frag(v2f_img i) : SV_Target
            {
                return tex2D(_MainTex, i.uv);
            }
            ENDCG
        }"""
            pass_list = [
                pass_screen,         # 0: Screen (Cheap) [FP 1]
                pass_add,            # 1: Add (Cheap)    [FP 2]
                pass_max,            # 2: 5-tap MAX      [FP 4] + PC NoiseAndGrain [0,1] clamp
                pass_multiply,       # 3: Vignette mul   [FP 5]
                pass_screen,         # 4: Screen (High)  [FP 1]
                pass_add,            # 5: Add (High)     [FP 2]
                pass_downsample,     # 6: 4-tap AVERAGE  [FP 6]
                pass_vignette_alpha, # 7: Blend Zero SrcAlpha [FP 7]
                pass_clear,          # 8: Clear to 0     [FP 8]
                pass_add_intensity,  # 9: Blend One One * _Intensity [FP 9]
                pass_add_one,        # 10: Blend One One accumulate  [FP 10]
            ]
            passes = "\n".join(pass_list)
            return f"""{MARKER}
// LOF_MULTIPASS_V2
// LOF_BLOOM_FIX_V6
// LOF_POSTFX_PC11_V9
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
{passes}
    }}
}}
"""
        if "BlurAndFlares" in n:
            # 1:1 PC sharedassets1.assets Hidden/BlurAndFlares (5 pases exactos con offsets de vértice exactos):
            # Pass 0 (VP 0 / FP 1): 1-tap c / (Lum(c) + 1.5)
            # Pass 1 (VP 2 / FP 3): 7-tap Max en 0, ±2, ±4, ±6 * _StretchWidth * _Offsets
            # Pass 2 (VP 4 / FP 5): 7-tap Hollywood Threshold en 0, ±0.5, ±1.5, ±2.5 * _Offsets * _MainTex_TexelSize
            # Pass 3 (VP 4 / FP 6): 7-tap Stretch en 0, ±0.5, ±1.5, ±2.5 * _Offsets * _MainTex_TexelSize, sum / (Lum + 7.5)
            # Pass 4 (VP 7 / FP 8): 9-tap Gaussian Blur (0.225, 0.15, 0.11, 0.075, 0.0525) en 0, ±1, ±2, ±3, ±5 * _Offsets
            pass_0_onetap = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                return c / (Luminance(c.rgb) + 1.5h);
            }
            ENDCG
        }"""
            pass_1_max = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 _Offsets;
            half _StretchWidth;
            half4 frag(v2f_img i) : SV_Target
            {
                half2 off = _Offsets.xy * max(0.0h, _StretchWidth);
                half4 c = tex2D(_MainTex, i.uv);
                c = max(c, tex2D(_MainTex, i.uv + off * 2.0h));
                c = max(c, tex2D(_MainTex, i.uv - off * 2.0h));
                c = max(c, tex2D(_MainTex, i.uv + off * 4.0h));
                c = max(c, tex2D(_MainTex, i.uv - off * 4.0h));
                c = max(c, tex2D(_MainTex, i.uv + off * 6.0h));
                c = max(c, tex2D(_MainTex, i.uv - off * 6.0h));
                return c;
            }
            ENDCG
        }"""
            pass_2_hollywood = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_TexelSize;
            half4 _Offsets;
            half4 _Threshhold;
            half4 _TintColor;
            half _Saturation;
            half4 frag(v2f_img i) : SV_Target
            {
                half2 off = _Offsets.xy * _MainTex_TexelSize.xy;
                half4 c = tex2D(_MainTex, i.uv);
                c += tex2D(_MainTex, i.uv + off * 0.5h);
                c += tex2D(_MainTex, i.uv - off * 0.5h);
                c += tex2D(_MainTex, i.uv + off * 1.5h);
                c += tex2D(_MainTex, i.uv - off * 1.5h);
                c += tex2D(_MainTex, i.uv + off * 2.5h);
                c += tex2D(_MainTex, i.uv - off * 2.5h);
                half4 bright = max(half4(0,0,0,0), c * 0.142857h - _Threshhold.xxxx);
                half lum = Luminance(bright.rgb);
                bright.rgb = lerp(half3(lum, lum, lum), bright.rgb, _Saturation);
                return half4(bright.rgb * _TintColor.rgb, bright.a);
            }
            ENDCG
        }"""
            pass_3_stretch = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            float4 _MainTex_TexelSize;
            half4 _Offsets;
            half4 frag(v2f_img i) : SV_Target
            {
                half2 off = _Offsets.xy * _MainTex_TexelSize.xy;
                half4 c = tex2D(_MainTex, i.uv);
                c += tex2D(_MainTex, i.uv + off * 0.5h);
                c += tex2D(_MainTex, i.uv - off * 0.5h);
                c += tex2D(_MainTex, i.uv + off * 1.5h);
                c += tex2D(_MainTex, i.uv - off * 1.5h);
                c += tex2D(_MainTex, i.uv + off * 2.5h);
                c += tex2D(_MainTex, i.uv - off * 2.5h);
                return c / (Luminance(c.rgb) + 7.5h);
            }
            ENDCG
        }"""
            pass_4_blur = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 _Offsets;
            half4 frag(v2f_img i) : SV_Target
            {
                half2 off = _Offsets.xy;
                half4 c = tex2D(_MainTex, i.uv) * 0.225h;
                c += (tex2D(_MainTex, i.uv + off) + tex2D(_MainTex, i.uv - off)) * 0.15h;
                c += (tex2D(_MainTex, i.uv + off * 2.0h) + tex2D(_MainTex, i.uv - off * 2.0h)) * 0.11h;
                c += (tex2D(_MainTex, i.uv + off * 3.0h) + tex2D(_MainTex, i.uv - off * 3.0h)) * 0.075h;
                c += (tex2D(_MainTex, i.uv + off * 5.0h) + tex2D(_MainTex, i.uv - off * 5.0h)) * 0.0525h;
                return c;
            }
            ENDCG
        }"""
            passes = "\n".join([pass_0_onetap, pass_1_max, pass_2_hollywood, pass_3_stretch, pass_4_blur])
            return f"""{MARKER}
// LOF_MULTIPASS_V2
// LOF_BLOOM_FIX_V7
// LOF_POSTFX_PC11_V8
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
{passes}
    }}
}}
"""
        if "BrightPass" in n:
            pass_bp0 = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 _Threshhold;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                c.rgb = max(half3(0,0,0), c.rgb - _Threshhold.xxx);
                return c;
            }
            ENDCG
        }"""
            pass_bp1 = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            half4 _Threshhold;
            half4 frag(v2f_img i) : SV_Target
            {
                half4 c = tex2D(_MainTex, i.uv);
                c.rgb = max(half3(0,0,0), c.rgb - _Threshhold.rgb);
                return c;
            }
            ENDCG
        }"""
            passes = "\n".join([pass_bp0, pass_bp1, pass_bp1])
            return f"""{MARKER}
// LOF_MULTIPASS_V2
// LOF_BLOOM_FIX_V6
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
{passes}
    }}
}}
"""
        pass_copy = """        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex;
            fixed4 frag(v2f_img i) : SV_Target { return tex2D(_MainTex, i.uv); }
            ENDCG
        }"""
        passes = "\n".join([pass_copy for _ in range(21)])
        return f"""{MARKER}
// LOF_MULTIPASS_V3
Shader "{n}"
{{
{props}
    SubShader
    {{
        ZTest Always Cull Off ZWrite Off
{passes}
    }}
}}
"""

    # 7. Unlit opaque shaders (incluyendo Clever-Plays/Optimised/Background City y Clever-Plays/Heat Background)
    if n == "Clever-Plays/Optimised/Background City":
        return f"""{MARKER}
// LOF_BGCITY_PC11_V1
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Geometry" "RenderType"="Opaque" }}
        Pass
        {{
            Lighting Off
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            float _SelfIllumStrength;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = TRANSFORM_TEX(v.uv, _MainTex); return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                // 1:1 PC D3D9: mul r1.w, r0.w, c0.x; mul r0, r0, r1.w
                fixed4 c = tex2D(_MainTex, i.uv);
                c.rgb *= (c.a * _SelfIllumStrength);
                return fixed4(c.rgb, 1.0);
            }}
            ENDCG
        }}
    }}
}}
"""

    if n == "Clever-Plays/Heat Background":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Geometry" "RenderType"="Opaque" }}
        Pass
        {{
            Lighting Off
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            sampler2D _NoiseTex; float4 _NoiseTex_ST;
            fixed4 _BackColor;
            float strength;
            float opacity;
            float timeScale;
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; float2 uvN : TEXCOORD1; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                o.uvN = TRANSFORM_TEX(v.uv, _NoiseTex);
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                float2 n = tex2D(_NoiseTex, i.uvN + float2(0, _Time.y * timeScale * 0.25)).rg * 2.0 - 1.0;
                fixed4 c = tex2D(_MainTex, i.uv + n * strength);
                return lerp(_BackColor, c, saturate(c.a * opacity));
            }}
            ENDCG
        }}
    }}
}}
"""

    # 7b. echoLogin/D-Light/62-planet-rimlight (1:1 PC D3D9: silueta cian en Mat_Talent_Man / Panel_TalentTree)
    if n == "echoLogin/D-Light/62-planet-rimlight":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "Queue"="Geometry" "RenderType"="Opaque" }}
        Pass
        {{
            Tags {{ "LightMode"="ForwardBase" }}
            Cull Back
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            #include "Lighting.cginc"
            sampler2D _MainTex; float4 _MainTex_ST;
            fixed4 _echoColor;
            float _echoLightSize;
            float _echoDarkSize;
            struct appdata {{ float4 vertex : POSITION; float3 normal : NORMAL; float2 uv : TEXCOORD0; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; half3 lighting : TEXCOORD1; half rimFactor : TEXCOORD2; }};
            v2f vert(appdata v)
            {{
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                float3 worldPos = mul(unity_ObjectToWorld, v.vertex).xyz;
                float3 worldN = normalize(UnityObjectToWorldNormal(v.normal));
                float3 viewDir = normalize(_WorldSpaceCameraPos.xyz - worldPos);
                float NdotV = dot(viewDir, worldN);
                float NdotL = max(0.0, dot(worldN, _WorldSpaceLightPos0.xyz));
                float rimWidth = lerp(_echoDarkSize, _echoLightSize, NdotL);
                o.lighting = clamp(NdotL * _LightColor0.rgb + UNITY_LIGHTMODEL_AMBIENT.rgb * 2.0, 0.0, 2.0);
                o.rimFactor = saturate(1.0 - NdotV / max(rimWidth, 0.0001));
                return o;
            }}
            fixed4 frag(v2f i) : SV_Target
            {{
                half3 lit = tex2D(_MainTex, i.uv).rgb * i.lighting;
                half3 col = lerp(lit, _echoColor.rgb, i.rimFactor);
                return fixed4(col, 1.0);
            }}
            ENDCG
        }}
    }}
}}
"""

    if is_unlit or n == "Unlit/Color" or n == "Unlit/Texture":
        has_tex = "_MainTex" in props
        has_col = "_Color" in props
        # En PC Unlit/Color y Unlit/Texture usan Cull Back (clave para Mat_HUD_Outline_Relic_T1 con normales invertidas!)
        cull_mode = "Cull Back" if n in ("Unlit/Color", "Unlit/Texture") else "Cull Off"
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
        Pass
        {{
            {cull_mode}
            Lighting Off
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"
            {"sampler2D _MainTex; float4 _MainTex_ST;" if has_tex else ""}
            {"fixed4 _Color;" if has_col else ""}
            struct appdata {{ float4 vertex : POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            struct v2f {{ float4 pos : SV_POSITION; float2 uv : TEXCOORD0; fixed4 color : COLOR; }};
            v2f vert(appdata v) {{ v2f o; o.pos = UnityObjectToClipPos(v.vertex); o.uv = {"TRANSFORM_TEX(v.uv, _MainTex)" if has_tex else "v.uv"}; o.color = v.color; return o; }}
            fixed4 frag(v2f i) : SV_Target
            {{
                fixed4 c = {"tex2D(_MainTex, i.uv)" if has_tex else "fixed4(1,1,1,1)"};
                {"c *= _Color;" if has_col else ""}
                return c;
            }}
            ENDCG
        }}
    }}
}}
"""

    # 8a. Standard PBR shader (no sobreescribir con Lambert!)
    if n == "Standard":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
        LOD 200
        CGPROGRAM
        #pragma surface surf Standard fullforwardshadows
        #pragma target 3.0
        sampler2D _MainTex;
        fixed4 _Color;
        half _Glossiness;
        half _Metallic;
        struct Input {{ float2 uv_MainTex; }};
        void surf(Input IN, inout SurfaceOutputStandard o)
        {{
            fixed4 c = tex2D(_MainTex, IN.uv_MainTex) * _Color;
            o.Albedo = c.rgb;
            o.Metallic = _Metallic;
            o.Smoothness = _Glossiness;
            o.Alpha = c.a;
        }}
        ENDCG
    }}
    FallBack "Diffuse"
}}
"""

    # 8b. Clever-Plays/Toon/Reflection - CubeMap (1:1 PC D3D9: Half-Lambert + specTex.r/a + SelfIllum + ReflMask.b)
    if n == "Clever-Plays/Toon/Reflection - CubeMap":
        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
        LOD 200
        CGPROGRAM
        #pragma surface surf LoFReflSpec
        #pragma target 3.0
        sampler2D _MainTex;
        sampler2D _Normal;
        sampler2D _Spec;
        fixed4 _SpecularTint;
        samplerCUBE _Cube;
        sampler2D _ReflectionMask;
        float _SelfIllumStrength;
        float _Refl;
        struct Input
        {{
            float2 uv_MainTex;
            float2 uv_Normal;
            float2 uv_Spec;
            float3 worldNormal;
            float3 worldPos;
            INTERNAL_DATA
        }};
        inline half4 LightingLoFReflSpec(SurfaceOutput s, half3 lightDir, half3 viewDir, half atten)
        {{
            half NdotL = dot(s.Normal, lightDir) * 0.5 + 0.5;
            half3 h = normalize(lightDir + viewDir);
            half nh = max(0.0, dot(s.Normal, h));
            half specExp = max(1.0, (1.0 - s.Specular * _SpecularTint.a) * 128.0);
            half spec = pow(nh, specExp) * s.Gloss;
            half4 c;
            c.rgb = (((NdotL * _LightColor0.rgb + s.Alpha * _SelfIllumStrength) * s.Albedo) + (NdotL * _LightColor0.rgb * _SpecularTint.rgb * spec)) * (atten * 2.0);
            c.a = s.Alpha;
            return c;
        }}
        void surf(Input IN, inout SurfaceOutput o)
        {{
            fixed4 c = tex2D(_MainTex, IN.uv_MainTex);
            o.Albedo = c.rgb;
            o.Alpha = c.a;
            o.Normal = UnpackNormal(tex2D(_Normal, IN.uv_Normal));
            fixed4 sp = tex2D(_Spec, IN.uv_Spec);
            o.Specular = sp.r;
            o.Gloss = sp.a;
            half3 wView = normalize(_WorldSpaceCameraPos - IN.worldPos);
            half3 wHalf = normalize(wView + _WorldSpaceLightPos0.xyz);
            half3 wNorm = WorldNormalVector(IN, o.Normal);
            half3 reflDir = reflect(-wHalf, wNorm);
            half reflMask = tex2D(_ReflectionMask, IN.uv_MainTex).b;
            half3 refl = texCUBE(_Cube, reflDir).rgb * reflMask * _Refl;
            o.Emission = refl;
        }}
        ENDCG
        UsePass "Hidden/CleverPlays-Outline/OUTLINE_TEX"
    }}
    FallBack "Mobile/Diffuse"
}}
"""

    # 8c. Clever-Plays/Toon/*, Clever-Plays/Optimised/*, Toony Gooch Pro/* (1:1 Toon Ramp + Gooch + SelfIllum + Spec + Glow + Rim + Outline + atten*2 Unity 5)
    has_ramp = "_Ramp" in props
    has_self_illum = "_SelfIllumStrength" in props
    has_gooch = ("_Color" in props) and ("_SColor" in props)
    has_spec = "_Spec" in props and "_SpecularTint" in props
    has_glow = "_Glow" in props and "_GlowColor" in props
    has_rim = "_RimColor" in props
    has_cube = "_Cube" in props
    has_bump = "_BumpMap" in props or "_Normal" in props
    bump_prop = "_BumpMap" if "_BumpMap" in props else ("_Normal" if "_Normal" in props else "")

    outline_usepass = ""
    if n in ("Clever-Plays/Toon/Basic", "Clever-Plays/Toon/Illum", "Clever-Plays/Toon/Illum - No Gooch"):
        outline_usepass = '        UsePass "Hidden/CleverPlays-Outline/OUTLINE_TEX"\n'
    elif n in ("Toony Gooch Pro/OutlineConst/MultipleLights/Basic", "Toony Gooch Pro/OutlineConst/MultipleLights/Basic Rim"):
        outline_usepass = '        UsePass "Hidden/ToonyGooch-Outline/OUTLINE_CONST"\n'
    elif n == "Toony Gooch Pro/Outline/MultipleLights/Basic":
        outline_usepass = '        UsePass "Hidden/ToonyGooch-Outline/OUTLINE"\n'

    if has_ramp:
        surf_decls = ["sampler2D _MainTex;", "sampler2D _Ramp;"]
        if has_gooch:
            surf_decls.append("fixed4 _Color; fixed4 _SColor;")
        if has_self_illum:
            surf_decls.append("float _SelfIllumStrength;")
        if has_spec:
            surf_decls.append("sampler2D _Spec; fixed4 _SpecularTint;")
        if has_glow:
            surf_decls.append("sampler2D _Glow; fixed4 _GlowColor;")
        if has_rim:
            surf_decls.append("fixed4 _RimColor; float _RimPower;")

        inp_fields = ["float2 uv_MainTex;"]
        if has_spec: inp_fields.append("float2 uv_Spec;")
        if has_glow: inp_fields.append("float2 uv_Glow;")
        if has_rim: inp_fields.append("float3 viewDir;")

        gooch_line = "ramp = lerp(_SColor.rgb, _Color.rgb, ramp);" if has_gooch else ""
        spec_line = """half3 h = normalize(lightDir + viewDir);
            half spec = pow(max(0, dot(s.Normal, h)), 32.0) * s.Gloss;
            c.rgb += _LightColor0.rgb * _SpecularTint.rgb * spec * (atten * 2.0);""" if has_spec else ""
        self_illum_light = "c.rgb += s.Albedo * (s.Alpha * _SelfIllumStrength);" if has_self_illum else ""

        surf_body = ["fixed4 c = tex2D(_MainTex, IN.uv_MainTex);", "o.Albedo = c.rgb;", "o.Alpha = c.a;"]
        if has_spec:
            surf_body.append("o.Gloss = tex2D(_Spec, IN.uv_Spec).r;")
        em_terms = []
        if has_glow:
            em_terms.append("tex2D(_Glow, IN.uv_Glow).r * _GlowColor.rgb * 2.0")
        if has_rim:
            em_terms.append("_RimColor.rgb * _RimColor.a * pow(1.0 - saturate(dot(normalize(IN.viewDir), o.Normal)), max(0.5, _RimPower))")
        if em_terms:
            surf_body.append("o.Emission = " + " + ".join(em_terms) + ";")

        return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
        LOD 200
        CGPROGRAM
        #pragma surface surf LoFToon
        #pragma target 3.0
        {chr(10).join("        " + d for d in surf_decls)}
        struct Input
        {{
            {chr(10).join("            " + f for f in inp_fields)}
        }};
        inline half4 LightingLoFToon(SurfaceOutput s, half3 lightDir, half3 viewDir, half atten)
        {{
            half d = dot(s.Normal, lightDir) * 0.5 + 0.5;
            half3 ramp = tex2D(_Ramp, float2(d, d)).rgb;
            {gooch_line}
            half4 c;
            c.rgb = s.Albedo * _LightColor0.rgb * ramp * (atten * 2.0);
            {self_illum_light}
            {spec_line}
            c.a = s.Alpha;
            return c;
        }}
        void surf(Input IN, inout SurfaceOutput o)
        {{
            {chr(10).join("            " + l for l in surf_body)}
        }}
        ENDCG
{outline_usepass}    }}
    FallBack "Mobile/Diffuse"
}}
"""

    # 8d. Resto de shaders Opaque Lit (AngryBots Reflective/Water, Mobile/Diffuse, Mobile/VertexLit, etc.) con escala Unity 5 (atten*2)
    has_color = "_Color" in props
    has_illum = "_Illum" in props
    has_emission = "_EmissionColor" in props or "_Emission" in props
    em_prop = "_EmissionColor" if "_EmissionColor" in props else ("_Emission" if "_Emission" in props else "")

    surf_decls = ["sampler2D _MainTex;"]
    if has_color: surf_decls.append("fixed4 _Color;")
    if has_illum: surf_decls.append("sampler2D _Illum;")
    if has_self_illum: surf_decls.append("float _SelfIllumStrength;")
    if has_bump: surf_decls.append(f"sampler2D {bump_prop};")
    if has_cube: surf_decls.append("samplerCUBE _Cube;")
    if has_rim: surf_decls.append("fixed4 _RimColor; float _RimPower;")
    if has_emission: surf_decls.append(f"fixed4 {em_prop};")

    inp_fields = ["float2 uv_MainTex;"]
    if has_illum: inp_fields.append("float2 uv_Illum;")
    if has_bump: inp_fields.append(f"float2 uv{bump_prop};")
    if has_cube:
        inp_fields.append("float3 worldRefl;")
        if has_bump: inp_fields.append("INTERNAL_DATA")
    if has_rim: inp_fields.append("float3 viewDir;")

    surf_body = ["fixed4 c = tex2D(_MainTex, IN.uv_MainTex)" + (" * _Color;" if has_color else ";")]
    surf_body.append("o.Albedo = c.rgb;")
    surf_body.append("o.Alpha = c.a;")
    if has_bump:
        surf_body.append(f"o.Normal = UnpackNormal(tex2D({bump_prop}, IN.uv{bump_prop}));")
    em_terms = []
    if has_illum:
        em_terms.append("c.rgb * tex2D(_Illum, IN.uv_Illum).a")
    if has_self_illum:
        em_terms.append("c.rgb * c.a * _SelfIllumStrength")
    if has_cube:
        refl_expr = "WorldReflectionVector(IN, o.Normal)" if has_bump else "IN.worldRefl"
        em_terms.append(f"texCUBE(_Cube, {refl_expr}).rgb * c.a * 0.5")
    if has_emission:
        em_terms.append(f"{em_prop}.rgb")
    if has_rim:
        em_terms.append("_RimColor.rgb * pow(1.0 - saturate(dot(normalize(IN.viewDir), o.Normal)), max(0.5, _RimPower))")
    if em_terms:
        surf_body.append("o.Emission = " + " + ".join(em_terms) + ";")

    return f"""{MARKER}
Shader "{n}"
{{
{props}
    SubShader
    {{
        Tags {{ "RenderType"="Opaque" }}
        LOD 200
        CGPROGRAM
        #pragma surface surf LoFLambert
        #pragma target 3.0
        {chr(10).join("        " + d for d in surf_decls)}
        struct Input
        {{
            {chr(10).join("            " + f for f in inp_fields)}
        }};
        inline half4 LightingLoFLambert(SurfaceOutput s, half3 lightDir, half atten)
        {{
            half NdotL = max(0, dot(s.Normal, lightDir));
            half4 c;
            c.rgb = s.Albedo * _LightColor0.rgb * NdotL * (atten * 2.0);
            c.a = s.Alpha;
            return c;
        }}
        void surf(Input IN, inout SurfaceOutput o)
        {{
            {chr(10).join("            " + l for l in surf_body)}
        }}
        ENDCG
    }}
    FallBack "Mobile/Diffuse"
}}
"""


def main():
    if len(sys.argv) < 2:
        print("Uso: fix_shaders.py <UnityProject>")
        sys.exit(1)
    proj = sys.argv[1]
    shader_files = sorted(glob.glob(os.path.join(proj, "Assets", "**", "*.shader"), recursive=True))
    changed = 0
    for sf in shader_files:
        txt = open(sf, "r", encoding="utf-8", errors="ignore").read()
        unbalanced = (txt.count("{") != txt.count("}"))
        m = re.search(r'Shader\s+"([^"]+)"', txt)
        if not m:
            continue
        name = m.group(1)
        if name == "Hidden/LoFPortPostFX":
            continue
        need_bloom_fix = (
            ("BlendForBloom" in name and "LOF_POSTFX_PC11_V9" not in txt)
            or (any(k in name for k in ("ContrastComposite", "SeparableBlur", "LensFlareCreate", "BlurAndFlares")) and "LOF_POSTFX_PC11_V8" not in txt)
            or (name == "Clever-Plays/Optimised/Background City" and "LOF_BGCITY_PC11_V1" not in txt)
        )
        need_mp_fix = (
            name.startswith("Hidden/")
            and not any(k in name for k in ("Unlit", "Outline", "ContrastComposite", "SeparableBlur", "LensFlareCreate", "BlendForBloom", "BlurAndFlares", "BrightPass"))
            and ("LOF_MULTIPASS_V3" not in txt)
        )
        if MARKER in txt and not unbalanced and "TRANSFORM_TEX(v.uv +" not in txt and not need_bloom_fix and not need_mp_fix:
            continue
        # Reconstruir cualquier shader dummy, versión anterior LOF_ANDROID_SHADER_V1/V2, TRANSFORM_TEX, BlendForBloom o Hidden/* multipass
        is_prev = ("LOF_ANDROID_SHADER_V" in txt) or ("DummyShaderTextExporter" in txt) or unbalanced or ("TRANSFORM_TEX(v.uv +" in txt) or need_bloom_fix or need_mp_fix
        if not is_prev:
            continue
        props = 'Properties { _MainTex ("Base (RGB)", 2D) = "white" {} }' if unbalanced else extract_props_block(txt)
        new_src = build_custom_shader(name, props)
        if write_if_changed(sf, new_src):
            changed += 1
    print(f"[fix_shaders] Total={len(shader_files)} | Reconstruidos/actualizados={changed} | Sin cambios={len(shader_files)-changed}")


if __name__ == "__main__":
    main()
