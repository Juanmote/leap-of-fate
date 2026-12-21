#!/usr/bin/env python3
"""Genera tools/generica/texformats.tsv: para cada textura del proyecto, el formato que tiene en PC.
Las DXT1/DXT5 pasan a RGBA32 (la APK genérica las descomprime de la copia del usuario).
Uso: gen_texformats.py UnityProject/Assets CARPETA_LoF_Data salida.tsv"""
import os
import re
import sys
from collections import defaultdict
import UnityPy
from UnityPy.enums import TextureFormat

assets, data, out = sys.argv[1:4]
MAP = {
    "DXT1": "RGBA32",
    "DXT5": "RGBA32",
    "RGBA32": "RGBA32",
    "ARGB32": "ARGB32",
    "RGB24": "RGB24",
    "Alpha8": "Alpha8",
    "ARGB4444": "ARGB16",
    "RGBA4444": "RGBA16",
    "RGB565": "RGB16",
}

env = UnityPy.load(data)
top = set(os.listdir(data))
pc = defaultdict(list)
pc_lower = defaultdict(list)

for o in env.objects:
    if o.type.name != "Texture2D" or o.assets_file is None or os.path.basename(o.assets_file.name) not in top:
        continue
    t = o.read()
    if t.m_Width == 0:
        continue
    mips = getattr(t, "m_MipCount", 1) or 1
    entry = (TextureFormat(t.m_TextureFormat).name, mips > 1, t.m_Width, t.m_Height)
    pc[t.m_Name].append(entry)
    pc_lower[t.m_Name.lower()].append(entry)

rows, missing = [], []
for root, _, files in os.walk(assets):
    norm_root = root.replace("\\", "/")
    if any(skip in norm_root for skip in ("/PortAndroid", "/AppIcon", "/Cubemap")):
        continue
    for f in files:
        if not f.lower().endswith((".png", ".tga", ".exr")):
            continue
        stem = os.path.splitext(f)[0]
        base_cf = re.sub(r"__casefix\d+$", "", stem)
        base_num = re.sub(r"_\d+$", "", base_cf)
        base_lc = re.sub(r"_lc$", "", base_cf)
        cands = (
            pc.get(stem)
            or pc.get(base_cf)
            or pc.get(base_num)
            or pc.get(base_lc)
            or pc_lower.get(stem.lower())
            or pc_lower.get(base_cf.lower())
            or pc_lower.get(base_num.lower())
        )
        rel = os.path.relpath(os.path.join(root, f), os.path.dirname(assets)).replace("\\", "/")
        if not cands:
            missing.append(rel)
            continue
        # Si hay varios candidatos (p. ej. Tex_Lvl2GroundInner_NRM con 9 mips y 1 mip),
        # preferir el que coincida con el sufijo _0 si existe, o el primero
        pick = cands[0]
        if len(cands) > 1 and re.search(r"_0$", base_cf):
            pick = cands[-1]
        fmt, mip = pick[0], pick[1]
        if fmt not in MAP:
            missing.append(rel + " (" + fmt + ")")
            continue
        rows.append("%s\t%s\t%d" % (rel, MAP[fmt], 1 if mip else 0))

rows.sort()
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with open(out, "w", encoding="utf-8", newline="\n") as fh:
    fh.write("# ruta\tformato en Android\tmipmaps  (generado por tools/generica/gen_texformats.py)\n" + "\n".join(rows) + "\n")

print("texturas:", len(rows), "sin pareja:", len(missing))
for m in missing[:30]:
    print("  ", m)
