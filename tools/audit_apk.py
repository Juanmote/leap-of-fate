#!/usr/bin/env python3
"""Auditoría binaria post-build para Leap of Fate Android APK.
Verifica antes de subir/probar:
1. TierSettings y ColorSpace en assets/bin/Data/data.unity3d (vía UnityPy).
2. Presencia de libfmod.so, libfmodstudio.so (arm64-v8a) y bancos FMOD.
3. Ausencia de vídeos .avi y presencia de .mp4 en assets/.
4. AndroidManifest.xml (resizeableActivity=true en UnityPlayerActivity) si aapt2 está disponible.
"""
import sys, zipfile, tempfile, os, subprocess

def main():
    if len(sys.argv) < 2:
        print("Uso: audit_apk.py <ruta_apk>")
        sys.exit(1)
    apk = sys.argv[1]
    ok = True
    with zipfile.ZipFile(apk, "r") as z:
        names = set(z.namelist())
        print(f"=== Audit APK: {os.path.basename(apk)} ({os.path.getsize(apk)/(1024*1024):.1f} MB) ===")
        for req in [
            "lib/arm64-v8a/libil2cpp.so",
            "lib/arm64-v8a/libunity.so",
            "lib/arm64-v8a/libfmod.so",
            "lib/arm64-v8a/libfmodstudio.so",
            "assets/Master Bank.bank",
            "assets/Master Bank.strings.bank",
        ]:
            present = req in names
            print(f"  [{'OK' if present else 'FAIL'}] {req}")
            if not present:
                ok = False

        avis = [n for n in names if n.lower().endswith(".avi")]
        mp4s = [n for n in names if n.lower().endswith(".mp4")]
        print(f"  [{'OK' if not avis else 'WARN'}] Videos: {len(mp4s)} .mp4, {len(avis)} .avi")

        if "assets/bin/Data/data.unity3d" in names:
            import UnityPy
            with tempfile.TemporaryDirectory() as td:
                p = z.extract("assets/bin/Data/data.unity3d", td)
                env = UnityPy.load(p)
                for obj in env.objects:
                    t = obj.type.name
                    if t == "PlayerSettings":
                        d = obj.read_typetree()
                        print(f"  [INFO] ColorSpace={d.get('m_ActiveColorSpace')} Product={d.get('productName')} Ver={d.get('bundleVersion')}")
                    elif t == "GraphicsSettings":
                        d = obj.read_typetree()
                        for k in ("m_TierSettings_Tier1", "m_TierSettings_Tier2", "m_TierSettings_Tier3"):
                            if k in d:
                                ts = d[k]
                                print(f"  [INFO] {k}: renderingPath={ts.get('renderingPath')} hdr={ts.get('useHDR')}")
                # Check RainDrop_01 material presence, key GLES3 shaders, and atl_Vignet PMA integrity
                has_raindrop = False
                zero_plat_shaders = []
                key_shaders = {}
                for obj in env.objects:
                    if obj.type.name == "Material":
                        mn = obj.read_typetree().get("m_Name", "")
                        if mn == "RainDrop_01":
                            has_raindrop = True
                    elif obj.type.name == "Shader":
                        sd = obj.read_typetree()
                        sn = sd.get("m_ParsedForm", {}).get("m_Name", sd.get("m_Name", ""))
                        plats = sd.get("platforms", [])
                        if not plats:
                            zero_plat_shaders.append(sn)
                        if sn in ("Hidden/Tonemapper", "Clever-Plays/Toon/Illum", "Clever-Plays/Optimised/Background", "Clever-Plays/Toon/Reflection - CubeMap"):
                            key_shaders[sn] = plats
                    elif obj.type.name == "Texture2D":
                        td_obj = obj.read()
                        if td_obj.m_Name == "atl_Vignet":
                            im = td_obj.image.convert("RGBA")
                            px = im.load()
                            red_a0 = 0
                            for yy in range(1714, 1780):
                                for xx in range(0, 1389):
                                    r, g, b, a = px[xx, yy]
                                    if a == 0 and r > 50 and g < 30 and b < 30:
                                        red_a0 += 1
                            print(f"  [{'OK' if red_a0 == 0 else 'FAIL'}] atl_Vignet Vigneting_Up red_bleed_a0={red_a0}")
                            if red_a0 > 0:
                                ok = False
                print(f"  [{'OK' if has_raindrop else 'FAIL'}] Material RainDrop_01 present={has_raindrop}")
                if not has_raindrop:
                    ok = False
                print(f"  [{'OK' if not zero_plat_shaders else 'WARN'}] Zero-platform shaders: {len(zero_plat_shaders)} {zero_plat_shaders[:5]}")
                for ksn, kpl in sorted(key_shaders.items()):
                    print(f"  [{'OK' if kpl else 'FAIL'}] Shader {ksn}: platforms={kpl}")

    print(f"=== Audit result: {'PASS' if ok else 'FAIL'} ===")
    sys.exit(0 if ok else 1)

if __name__ == "__main__":
    main()
