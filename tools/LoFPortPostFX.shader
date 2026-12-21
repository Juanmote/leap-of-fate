Shader "Hidden/LoFPortPostFX"
{
    Properties
    {
        _MainTex ("Texture", 2D) = "white" {}
        _Filter ("Filter", Float) = 0
        _ColorMode ("ColorMode", Float) = 0
        _Brightness ("Brightness", Float) = 1.0
    }
    SubShader
    {
        Cull Off ZWrite Off ZTest Always
        Pass
        {
            CGPROGRAM
            #pragma vertex vert_img
            #pragma fragment frag
            #include "UnityCG.cginc"

            sampler2D _MainTex;
            float4 _MainTex_TexelSize;
            float _Filter;
            float _ColorMode;
            float _Brightness;

            float3 ApplyColorProfile(float3 c, float mode)
            {
                if (mode < 0.5)
                {
                    return c;
                }
                if (mode < 1.5)
                {
                    // Old TV: lifted blacks, softer highlights, slightly warm, lower saturation
                    float3 o = lerp(float3(16.0 / 255.0, 16.0 / 255.0, 16.0 / 255.0),
                                    float3(240.0 / 255.0, 240.0 / 255.0, 240.0 / 255.0), c);
                    float yy = dot(o, float3(0.299, 0.587, 0.114));
                    o = lerp(float3(yy, yy, yy), o, 0.82);
                    o.r += 8.0 / 255.0;
                    o.b -= 6.0 / 255.0;
                    return saturate(o);
                }
                if (mode < 2.5)
                {
                    // Vivid: deeper shadows and richer saturation
                    float3 o = pow(max(c, float3(0.0, 0.0, 0.0)), float3(1.12, 1.12, 1.12));
                    float yy = dot(o, float3(0.299, 0.587, 0.114));
                    o = lerp(float3(yy, yy, yy), o, 1.28);
                    return saturate(o);
                }
                if (mode < 3.5)
                {
                    // Night: moonlight cold shadows, slightly muted, warm highlights stay
                    float3 o = lerp(float3(6.0 / 255.0, 6.0 / 255.0, 6.0 / 255.0),
                                    float3(236.0 / 255.0, 236.0 / 255.0, 236.0 / 255.0), c);
                    float yy = dot(o, float3(0.299, 0.587, 0.114));
                    float t = 1.0 - yy;
                    o = lerp(float3(yy, yy, yy), o, 0.90);
                    o.r -= (22.0 / 255.0) * t;
                    o.g -= (6.0 / 255.0) * t;
                    o.b += (26.0 / 255.0) * t;
                    return saturate(o);
                }
                if (mode < 4.5)
                {
                    // Sepia: old photograph
                    float v = dot(c, float3(0.299, 0.587, 0.114));
                    float3 o = float3(0.10 + 0.95 * v, 0.06 + 0.80 * v, 0.03 + 0.58 * v);
                    return saturate(o);
                }
                // Green screen: 4 classic portable green shades (#0F380F, #306230, #8BAC0F, #9BBC0F)
                float y = dot(c, float3(0.299, 0.587, 0.114));
                float3 g0 = float3(15.0 / 255.0,  56.0 / 255.0, 15.0 / 255.0);
                float3 g1 = float3(48.0 / 255.0,  98.0 / 255.0, 48.0 / 255.0);
                float3 g2 = float3(139.0 / 255.0, 172.0 / 255.0, 15.0 / 255.0);
                float3 g3 = float3(155.0 / 255.0, 188.0 / 255.0, 15.0 / 255.0);
                float3 o = lerp(g0, g1, smoothstep(0.08, 0.24, y));
                o = lerp(o, g2, smoothstep(0.35, 0.52, y));
                o = lerp(o, g3, smoothstep(0.66, 0.84, y));
                return o;
            }

            fixed4 frag(v2f_img i) : SV_Target
            {
                float2 uv = i.uv;
                float2 px = _MainTex_TexelSize.xy;
                float2 res = max(_MainTex_TexelSize.zw, float2(1.0, 1.0));
                float2 suv = uv;
                float cornerVig = 1.0;

                // Curved CRT barrel distortion (bend = 0.045)
                if (_Filter > 4.5)
                {
                    float2 p = uv * 2.0 - 1.0;
                    float2 c = float2(
                        p.x / max(0.2, 1.0 - 0.045 * p.y * p.y),
                        p.y / max(0.2, 1.0 - 0.045 * p.x * p.x)
                    );
                    if (abs(c.x) > 1.0 || abs(c.y) > 1.0)
                    {
                        return fixed4(0.0, 0.0, 0.0, 1.0);
                    }
                    suv = c * 0.5 + 0.5;
                    float r2 = c.x * c.x * c.y * c.y;
                    cornerVig = saturate(1.0 - 0.35 * r2 - 0.06 * (c.x * c.x + c.y * c.y));
                }

                float3 col = tex2D(_MainTex, suv).rgb;

                if (_Filter > 0.5 && _Filter < 1.5)
                {
                    // Sharp smoothed
                    float3 n1 = tex2D(_MainTex, suv + float2( px.x,  0.0)).rgb;
                    float3 n2 = tex2D(_MainTex, suv + float2(-px.x,  0.0)).rgb;
                    float3 n3 = tex2D(_MainTex, suv + float2( 0.0,  px.y)).rgb;
                    float3 n4 = tex2D(_MainTex, suv + float2( 0.0, -px.y)).rgb;
                    float3 avg = (n1 + n2 + n3 + n4) * 0.25;
                    col = lerp(col, avg, 0.22);
                }
                else if (_Filter >= 1.5 && _Filter < 2.5)
                {
                    // Smooth
                    float3 s1 = tex2D(_MainTex, suv + float2( px.x,  px.y)).rgb;
                    float3 s2 = tex2D(_MainTex, suv + float2(-px.x,  px.y)).rgb;
                    float3 s3 = tex2D(_MainTex, suv + float2( px.x, -px.y)).rgb;
                    float3 s4 = tex2D(_MainTex, suv + float2(-px.x, -px.y)).rgb;
                    col = col * 0.44 + (s1 + s2 + s3 + s4) * 0.14;
                }

                col = ApplyColorProfile(col, _ColorMode);

                if (_Filter >= 2.5 && _Filter < 3.5)
                {
                    // Scanlines: periodo exacto de 4 píxeles enteros (2 claras, 1 suave, 1 oscura) sin líneas más gruesas
                    float py = floor(suv.y * res.y + 0.0001);
                    float m = py - floor(py * 0.25) * 4.0;
                    float dark = 1.0;
                    if (m >= 2.5) dark = 0.46;
                    else if (m >= 1.5) dark = 0.82;
                    col *= dark;
                }
                else if (_Filter >= 3.5)
                {
                    // CRT & Curved CRT
                    float k = clamp(floor(res.y / 240.0 + 0.5), 3.0, 6.0);
                    float t = frac((suv.y * res.y) / k) - 0.5;
                    float beam = 0.38 + 0.62 * exp(-(t * t) / (2.0 * 0.2 * 0.2));

                    float sub = fmod(floor(suv.x * res.x), 3.0);
                    float3 mask = float3(0.78, 0.78, 0.78);
                    if (sub < 0.5) mask.r = 1.0;
                    else if (sub < 1.5) mask.g = 1.0;
                    else mask.b = 1.0;

                    float3 g1 = ApplyColorProfile(tex2D(_MainTex, suv + float2( px.x * 2.0,  0.0)).rgb, _ColorMode);
                    float3 g2 = ApplyColorProfile(tex2D(_MainTex, suv + float2(-px.x * 2.0,  0.0)).rgb, _ColorMode);
                    float3 g3 = ApplyColorProfile(tex2D(_MainTex, suv + float2( 0.0,  px.y * 2.0)).rgb, _ColorMode);
                    float3 g4 = ApplyColorProfile(tex2D(_MainTex, suv + float2( 0.0, -px.y * 2.0)).rgb, _ColorMode);
                    float3 glow = col * 0.4 + (g1 + g2 + g3 + g4) * 0.15;

                    col = col * (beam * mask) + glow * 0.28;
                    col *= cornerVig;
                }

                col *= _Brightness;
                return fixed4(saturate(col), 1.0);
            }
            ENDCG
        }
    }
    Fallback Off
}
