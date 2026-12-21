#!/usr/bin/env python3
"""APK genérica (launcher sin copyright) de Leap of Fate.

A partir de la compilación split binary de Unity (APK + OBB) y de la copia legal de PC (LoF_Data):
  - crea el «molde»: las entradas de la OBB con todas las texturas, audios y fuentes originales puestos a cero,
  - genera un manifiesto con las instrucciones para rellenar el molde desde LoF_Data + bancos FMOD (tamaño y CRC32),
  - comprueba bit a bit que la reconstrucción coincide con la OBB y calcula los CRC32 exactos,
  - empaqueta moldes y manifiestos en assets/lof/ de la APK genérica, verificando que no quede contenido con copyright.

Uso: make_generic.py APK OBB SALIDA.apk VARIANTE=CARPETA_LoF_Data [...]
"""
import hashlib
import io
import os
import re
import resource
import struct
import sys
import tempfile
import zipfile
import zlib
from collections import defaultdict

try:
    _soft, _hard = resource.getrlimit(resource.RLIMIT_NOFILE)
    resource.setrlimit(resource.RLIMIT_NOFILE, (min(65536, _hard), _hard))
except Exception:
    pass

import numpy as np
import UnityPy
from UnityPy.enums import TextureFormat

MIN_RUN = 64
BANKS = [
    "StreamingAssets/Master Bank.bank",
    "StreamingAssets/Master Bank.strings.bank",
]


def log(*a):
    print(*a, flush=True)


# ---------------------------------------------------------------- DXT (idéntico a LoFObbBuilder.java)
def decode_dxt(data, w, h, dxt5):
    bs = 16 if dxt5 else 8
    bw, bh = max(1, (w + 3) // 4), max(1, (h + 3) // 4)
    b = np.frombuffer(data, np.uint8, bw * bh * bs).reshape(bw * bh, bs)
    n = len(b)
    row_idx = np.arange(n)[:, None]
    out_a = None
    if dxt5:
        a0 = b[:, 0].astype(np.int32)
        a1 = b[:, 1].astype(np.int32)
        tab = np.empty((n, 8), np.uint8)
        tab[:, 0] = a0
        tab[:, 1] = a1
        big = a0 > a1
        for i in range(1, 7):
            v6 = ((7 - i) * a0 + i * a1) // 7
            if i < 5:
                v4 = ((5 - i) * a0 + i * a1) // 5
                tab[:, i + 1] = np.where(big, v6, v4)
            elif i == 5:
                tab[:, 6] = np.where(big, v6, 0)
            else:
                tab[:, 7] = np.where(big, v6, 255)
        bits = (
            b[:, 2].astype(np.uint64)
            | (b[:, 3].astype(np.uint64) << 8)
            | (b[:, 4].astype(np.uint64) << 16)
            | (b[:, 5].astype(np.uint64) << 24)
            | (b[:, 6].astype(np.uint64) << 32)
            | (b[:, 7].astype(np.uint64) << 40)
        )
        aidx = ((bits[:, None] >> (3 * np.arange(16, dtype=np.uint64))) & 7).astype(np.int32)
        out_a = tab[row_idx, aidx]
        cb = b[:, 8:16]
    else:
        cb = b
    c0 = cb[:, 0].astype(np.int32) | (cb[:, 1].astype(np.int32) << 8)
    c1 = cb[:, 2].astype(np.int32) | (cb[:, 3].astype(np.int32) << 8)

    r0 = ((c0 >> 11) & 31) * 255 // 31
    g0 = ((c0 >> 5) & 63) * 255 // 63
    b0 = (c0 & 31) * 255 // 31
    r1 = ((c1 >> 11) & 31) * 255 // 31
    g1 = ((c1 >> 5) & 63) * 255 // 63
    b1 = (c1 & 31) * 255 // 31

    four = (c0 > c1) | dxt5
    pal = np.empty((n, 4, 4), np.uint8)
    pal[:, 0, 0] = r0; pal[:, 0, 1] = g0; pal[:, 0, 2] = b0; pal[:, 0, 3] = 255
    pal[:, 1, 0] = r1; pal[:, 1, 1] = g1; pal[:, 1, 2] = b1; pal[:, 1, 3] = 255
    pal[:, 2, 0] = np.where(four, (2 * r0 + r1) // 3, (r0 + r1) // 2)
    pal[:, 2, 1] = np.where(four, (2 * g0 + g1) // 3, (g0 + g1) // 2)
    pal[:, 2, 2] = np.where(four, (2 * b0 + b1) // 3, (b0 + b1) // 2)
    pal[:, 2, 3] = 255
    pal[:, 3, 0] = np.where(four, (r0 + 2 * r1) // 3, 0)
    pal[:, 3, 1] = np.where(four, (g0 + 2 * g1) // 3, 0)
    pal[:, 3, 2] = np.where(four, (b0 + 2 * b1) // 3, 0)
    pal[:, 3, 3] = np.where(four, 255, 0)

    idx = (
        cb[:, 4].astype(np.uint32)
        | (cb[:, 5].astype(np.uint32) << 8)
        | (cb[:, 6].astype(np.uint32) << 16)
        | (cb[:, 7].astype(np.uint32) << 24)
    )
    ci = ((idx[:, None] >> (2 * np.arange(16, dtype=np.uint32))) & 3).astype(np.int32)
    px = pal[row_idx, ci]  # (n, 16, 4) uint8
    if dxt5:
        px[:, :, 3] = out_a
    img = px.reshape(bh, bw, 4, 4, 4).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 4)
    return img[:h, :w].tobytes()


BPP = {
    "RGBA32": 4,
    "ARGB32": 4,
    "BGRA32": 4,
    "ARGB4444": 2,
    "RGBA4444": 2,
    "RGB565": 2,
    "RGB24": 3,
    "Alpha8": 1,
    "R8": 1,
}


def level_size(fmt, w, h):
    if fmt in ("DXT1", "DXT5"):
        return max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * (8 if fmt == "DXT1" else 16)
    return w * h * BPP[fmt]


def levels(fmt, w, h, mips):
    out, off = [], 0
    for i in range(mips):
        lw, lh = max(1, w >> i), max(1, h >> i)
        s = level_size(fmt, lw, lh)
        out.append((off, s, lw, lh))
        off += s
    return out, off


def tex_info(o):
    t = o.read()
    sd = getattr(t, "m_StreamData", None)
    fmt = TextureFormat(t.m_TextureFormat).name
    mips = getattr(t, "m_MipCount", None) or (1 if not getattr(t, "m_MipMap", False) else None)
    return t, fmt, mips, sd


def find_in_raw(o, blob):
    raw = o.get_raw_data()
    pos = raw.rfind(blob)
    if pos < 0:
        raise RuntimeError("No se encuentran los datos dentro del objeto %s" % o.path_id)
    return o.byte_start + pos


class Loc:
    def __init__(self, f, off, size):
        self.f, self.off, self.size = f, off, size


def texture_loc(o, t, sd):
    if sd is not None and sd.size:
        return Loc(os.path.basename(sd.path), sd.offset, sd.size)
    data = bytes(t.image_data)
    return Loc(os.path.basename(o.assets_file.name), find_in_raw(o, data), len(data))


class Copy:
    def __init__(self, data):
        self.data = data

    def size(self, name):
        return os.path.getsize(os.path.join(self.data, name))

    def read(self, name, off, size):
        with open(os.path.join(self.data, name), "rb") as fh:
            fh.seek(off)
            return fh.read(size)


def index_copy(copy):
    data = copy.data
    log("Leyendo la copia:", data)
    tex, tex_lower, aud, fonts = defaultdict(list), defaultdict(list), defaultdict(list), {}
    env = UnityPy.load(data)
    top = set(os.listdir(data))
    for o in env.objects:
        if o.assets_file is None or os.path.basename(o.assets_file.name) not in top \
                or not os.path.isfile(os.path.join(data, os.path.basename(o.assets_file.name))):
            continue
        tn = o.type.name
        if tn == "Texture2D":
            t, fmt, mips, sd = tex_info(o)
            if t.m_Width == 0:
                continue
            loc = texture_loc(o, t, sd)
            mips = mips or 1
            _, total = levels(fmt, t.m_Width, t.m_Height, mips) if fmt in BPP or fmt in ("DXT1", "DXT5") else ([], -1)
            if total != loc.size:
                log("  aviso: tamaño inesperado en", t.m_Name, fmt, total, loc.size)
            try:
                img = np.array(t.image.convert("RGBA"))
            except Exception:
                img = None
            rec = dict(name=t.m_Name, w=t.m_Width, h=t.m_Height, fmt=fmt, mips=mips, loc=loc, img=img)
            tex[t.m_Name].append(rec)
            tex_lower[t.m_Name.lower()].append(rec)
        elif tn == "AudioClip":
            a = o.read()
            r = a.m_Resource
            aud[a.m_Name].append(dict(
                name=a.m_Name,
                loc=Loc(os.path.basename(r.m_Source), r.m_Offset, r.m_Size),
                fmt=a.m_CompressionFormat,
                freq=a.m_Frequency,
                ch=a.m_Channels,
                bits=a.m_BitsPerSample,
                length=a.m_Length,
            ))
        elif tn == "Font":
            f = o.read()
            fd = bytes(bytearray(f.m_FontData)) if f.m_FontData else b""
            if len(fd) > 1024:
                fonts[hashlib.sha1(fd).hexdigest()] = Loc(os.path.basename(o.assets_file.name), find_in_raw(o, fd), len(fd))
    log("  texturas %d, audios %d, fuentes %d" % (sum(map(len, tex.values())), sum(map(len, aud.values())), len(fonts)))
    return tex, tex_lower, aud, fonts


def bank_lines(copy):
    out = []
    for rel in BANKS:
        p = os.path.join(copy.data, rel)
        with open(p, "rb") as fh:
            d = fh.read()
        out.append("B\t%s\t%d\t%08x" % (rel, len(d), zlib.crc32(d) & 0xFFFFFFFF))
    return out


class Gen:
    def __init__(self, obb, copy):
        self.copy = copy
        self.zobb = zipfile.ZipFile(obb)
        self.entries = [
            i for i in self.zobb.infolist()
            if not i.is_dir() and not i.filename.lower().endswith((".bank", ".mp4", ".avi"))
        ]
        self.chunks = defaultdict(list)
        for e in self.entries:
            m = re.match(r"(.*)\.split(\d+)$", e.filename)
            if m:
                self.chunks[m.group(1)].append((int(m.group(2)), e.filename))
            else:
                self.chunks[e.filename].append((0, e.filename))
        self.molde = {}
        for lg, lst in self.chunks.items():
            lst.sort()
            self.molde[lg] = bytearray(b"".join(self.zobb.read(n) for _, n in lst))
        # Copia inmutable de los .resS/.resource para decodificar imágenes en memoria sin abrir descriptores
        self.res_cabs = {}
        for lg, data in self.molde.items():
            base = os.path.basename(lg)
            if base.endswith(".resS") or base.endswith(".resource"):
                self.res_cabs[base] = bytes(data)
        self.by_base = {}
        for lg in self.chunks:
            self.by_base.setdefault(os.path.basename(lg), lg)
        self.cmds = defaultdict(list)
        self.srcs = {}
        self.report = defaultdict(int)
        self.port_items = []

    def src(self, name):
        if name not in self.srcs:
            self.srcs[name] = self.copy.size(name)
        return name

    def entry(self, base):
        e = self.by_base.get(base)
        if e is None:
            raise RuntimeError("No está en la OBB: " + base)
        return e

    def fill(self, entry, dst, length, src, srcoff, srclen, mode, w=0, h=0):
        self.molde[entry][dst:dst + length] = bytes(length)
        self.cmds[entry].append((dst, length, self.src(src), srcoff, srclen, mode, w, h))

    def load_obb_env(self):
        """Carga todos los archivos lógicos de assets/bin/Data/ en memoria UNA sola vez (0 descriptores OS)."""
        if hasattr(self, "_obb_env"):
            return self._obb_env
        env = UnityPy.Environment()
        for rname, rbytes in self.res_cabs.items():
            env.cabs[rname] = io.BytesIO(rbytes)
        for lg in sorted(self.chunks):
            if not lg.startswith("assets/bin/Data/"):
                continue
            rel = lg[len("assets/bin/Data/"):]
            if "/" in rel:
                continue
            if rel.endswith((".resS", ".resource", ".json", ".txt", ".dat", ".config")) or rel == "unity_app_guid":
                continue
            raw = bytes(self.molde[lg])
            if len(raw) < 20:
                continue
            try:
                env.load_file(io.BytesIO(raw), name=rel)
            except Exception:
                continue
        self._obb_env = env
        return env

    def iter_objects(self, type_name):
        env = self.load_obb_env()
        for o in env.objects:
            if o.type.name == type_name and o.assets_file is not None:
                lg = self.entry(os.path.basename(o.assets_file.name))
                yield lg, o

    def textures(self, stex, stex_lower):
        for lg, o in self.iter_objects("Texture2D"):
            t, fmt, mips, sd = tex_info(o)
            if t.m_Width == 0:
                continue
            mips = mips or 1
            base_cf = re.sub(r"__casefix\d+$", "", t.m_Name)
            names = {
                t.m_Name,
                base_cf,
                re.sub(r"_\d+$", "", base_cf),
                re.sub(r"_lc$", "", base_cf),
            }
            cands = [s for n in names for s in stex.get(n, []) if s["w"] == t.m_Width and s["h"] == t.m_Height]
            if not cands:
                cands = [s for n in names for s in stex_lower.get(n.lower(), []) if s["w"] == t.m_Width and s["h"] == t.m_Height]
            if not cands:
                self.port_items.append("textura %s %dx%d" % (t.m_Name, t.m_Width, t.m_Height))
                continue
            if fmt not in BPP and fmt not in ("DXT1", "DXT5"):
                self.port_items.append("textura %s %dx%d (%s en la OBB)" % (t.m_Name, t.m_Width, t.m_Height, fmt))
                continue
            same_mip = [s for s in cands if s["mips"] == mips]
            if same_mip:
                cands = same_mip
            try:
                img = np.array(t.image.convert("RGBA"))
            except Exception:
                img = None
            best, bestd = None, None
            for s in cands:
                if img is None or s["img"] is None:
                    d = 1e9
                else:
                    vis = (img[..., 3] > 0) | (s["img"][..., 3] > 0)
                    d = float((np.abs(img.astype(int) - s["img"].astype(int)).max(-1) * vis).mean())
                if bestd is None or d < bestd:
                    best, bestd = s, d
            s = best
            loc = texture_loc(o, t, sd)
            entry = self.entry(loc.f) if sd is not None and sd.size else lg
            lv_o, tot_o = levels(fmt, t.m_Width, t.m_Height, mips)
            if tot_o != loc.size:
                raise RuntimeError("Tamaño raro en la OBB: %s %s %d/%d" % (t.m_Name, fmt, tot_o, loc.size))
            if s["mips"] != mips:
                log("  aviso: mipmaps distintos en %s (copia %d, OBB %d): se queda en el molde" % (t.m_Name, s["mips"], mips))
                self.port_items.append("textura %s (mipmaps)" % t.m_Name)
                continue
            lv_s, _ = levels(s["fmt"], s["w"], s["h"], s["mips"])
            dxt = s["fmt"] in ("DXT1", "DXT5")
            if dxt:
                if fmt != "RGBA32":
                    log("  aviso: %s DXT en la copia pero %s en la OBB: se queda en el molde" % (t.m_Name, fmt))
                    self.port_items.append("textura %s (DXT/%s)" % (t.m_Name, fmt))
                    continue
                mode = "dxt5" if s["fmt"] == "DXT5" else "dxt1"
                for (oo, osz, lw, lh), (so, ssz, _, _) in zip(lv_o, lv_s):
                    self.fill(entry, loc.off + oo, osz, s["loc"].f, s["loc"].off + so, ssz, mode, lw, lh)
                self.report["texturas DXT"] += 1
                continue
            if s["fmt"] != fmt:
                log("  aviso: %s con formato %s en la copia y %s en la OBB: se queda en el molde" % (t.m_Name, s["fmt"], fmt))
                self.port_items.append("textura %s (%s/%s)" % (t.m_Name, s["fmt"], fmt))
                continue
            if bestd == 0:
                self.fill(entry, loc.off, loc.size, s["loc"].f, s["loc"].off, loc.size, "copy")
                self.report["texturas idénticas"] += 1
                continue
            o0, sz0 = lv_o[0][0], lv_o[0][1]
            ob = np.frombuffer(bytes(self.molde[entry][loc.off + o0: loc.off + o0 + sz0]), np.uint8)
            sb = np.frombuffer(self.copy.read(s["loc"].f, s["loc"].off, sz0), np.uint8)
            eq = ob == sb
            if fmt == "RGBA32":
                op, sp = ob.reshape(-1, 4), sb.reshape(-1, 4)
                peq = (op == sp).all(1) | ((op[:, 3] == 0) & (sp[:, 3] == 0))
                eq = np.repeat(peq, 4)
            kept = 0
            n = len(eq)
            change = np.flatnonzero(np.diff(eq.astype(np.int8))) + 1
            bounds = np.concatenate([[0], change, [n]])
            for a, b in zip(bounds[:-1], bounds[1:]):
                if eq[a] and b - a >= MIN_RUN:
                    self.fill(entry, loc.off + o0 + a, b - a, s["loc"].f, s["loc"].off + a, b - a, "copy")
                else:
                    kept += b - a
            for (oo, osz, _, _), (so, ssz, _, _) in list(zip(lv_o, lv_s))[1:]:
                self.fill(entry, loc.off + oo, osz, s["loc"].f, s["loc"].off + so, osz, "copy")
            log("  parcheada %s %dx%d: %d bytes propios en el molde (%.1f %%)"
                % (t.m_Name, t.m_Width, t.m_Height, kept, 100.0 * kept / sz0))
            self.report["texturas parcheadas"] += 1

    def audio(self, saud):
        clips = defaultdict(list)
        for lg, o in self.iter_objects("AudioClip"):
            a = o.read()
            r = a.m_Resource
            cands = saud.get(a.m_Name) or saud.get(re.sub(r"_\d+$", "", a.m_Name), [])
            s = None
            if cands:
                s = min(cands, key=lambda c: (abs(c["length"] - a.m_Length), c["ch"] != a.m_Channels))
                if abs(s["length"] - a.m_Length) > 0.05:
                    log("  aviso: duración distinta en", a.m_Name, s["length"], a.m_Length)
            if s is None:
                self.port_items.append("audio " + a.m_Name)
            clips[os.path.basename(r.m_Source)].append((r.m_Offset, r.m_Size, lg, o, a, s))
        for res, lst in clips.items():
            entry = self.entry(res)
            old = bytes(self.molde[entry])
            new = bytearray()
            pending = []
            for off, size, lg, o, a, s in sorted(lst, key=lambda x: x[0]):
                while len(new) % 32:
                    new.append(0)
                pos = len(new)
                if s is None:
                    new += old[off:off + size]
                    nsize = size
                else:
                    nsize = s["loc"].size
                    new += bytes(nsize)
                    pending.append((pos, nsize, s))
                    self.report["audios"] += 1
                self.patch_clip(lg, o, a, pos, nsize, s)
            self.molde[entry] = new
            for pos, nsize, s in pending:
                self.cmds[entry].append((pos, nsize, self.src(s["loc"].f), s["loc"].off, nsize, "copy", 0, 0))

    def patch_clip(self, entry, o, a, offset, size, s):
        buf = self.molde[entry]
        end = o.byte_start + o.byte_size
        tail = struct.unpack_from("<QQi", buf, end - 20)
        r = a.m_Resource
        if tail != (r.m_Offset, r.m_Size, a.m_CompressionFormat):
            raise RuntimeError("Estructura de AudioClip inesperada en %s: %r" % (a.m_Name, tail))
        fmt = a.m_CompressionFormat if s is None else s["fmt"]
        struct.pack_into("<QQi", buf, end - 20, offset, size, fmt)
        if s is not None:
            nlen = struct.unpack_from("<i", buf, o.byte_start)[0]
            p = o.byte_start + 4 + ((nlen + 3) & ~3) + 4
            cur = struct.unpack_from("<iiif", buf, p)
            if cur[0] != a.m_Channels or cur[1] != a.m_Frequency or cur[2] != a.m_BitsPerSample:
                raise RuntimeError("Campos de AudioClip inesperados en %s: %r" % (a.m_Name, cur))
            struct.pack_into("<iiif", buf, p, s["ch"], s["freq"], s["bits"], s["length"])

    def fonts(self, sfonts):
        for lg, o in self.iter_objects("Font"):
            f = o.read()
            data = bytes(bytearray(f.m_FontData)) if f.m_FontData else b""
            if len(data) <= 1024:
                continue
            s = sfonts.get(hashlib.sha1(data).hexdigest())
            if s is None:
                self.port_items.append("fuente %s (%d bytes)" % (f.m_Name, len(data)))
                continue
            pos = find_in_raw(o, data)
            self.fill(lg, pos, len(data), s.f, s.off, len(data), "copy")
            self.report["fuentes"] += 1

    def locate(self, entry):
        if not hasattr(self, "_loc_map"):
            lm = {}
            for lg, lst in self.chunks.items():
                pos = 0
                for _, n in lst:
                    size = self.zobb.getinfo(n).file_size
                    lm[n] = (lg, pos, size)
                    pos += size
            self._loc_map = lm
        return self._loc_map[entry]

    def rebuild(self, entry):
        out = bytearray(self.molde[entry])
        for dst, ln, src, so, sl, mode, w, h in self.cmds[entry]:
            raw = self.copy.read(src, so, sl)
            data = raw if mode == "copy" else decode_dxt(raw, w, h, mode == "dxt5")
            if len(data) != ln:
                raise RuntimeError("Longitud distinta en %s" % entry)
            out[dst:dst + ln] = data
        return bytes(out)

    def write(self):
        # Liberar memoria de UnityPy antes de reconstruir/hashear la OBB
        if hasattr(self, "_obb_env"):
            del self._obb_env
        if hasattr(self, "res_cabs"):
            self.res_cabs.clear()
        import gc
        gc.collect()
        for lg in self.chunks:
            self.cmds[lg].sort()
            last = 0
            for c in self.cmds[lg]:
                if c[0] < last:
                    raise RuntimeError("Órdenes solapadas en " + lg)
                last = c[0] + c[1]
        body = []
        for name in sorted(self.srcs):
            body.append("S\t%s\t%d" % (name, self.srcs[name]))
        body.extend(bank_lines(self.copy))
        moldes = {}
        entries = []
        total_ok = 0
        # Agrupar entradas por archivo lógico para reconstruir y liberar uno a uno
        by_lg = defaultdict(list)
        for e in self.entries:
            lg, start, size = self.locate(e.filename)
            by_lg[lg].append((e, start, size))
        done_lg = 0
        for lg, elist in by_lg.items():
            rebuilt_lg = self.rebuild(lg) if self.cmds[lg] else bytes(self.molde[lg])
            cmds_lg = self.cmds[lg]
            is_single = len(self.chunks[lg]) == 1
            for e, start, size in elist:
                data = rebuilt_lg if is_single else rebuilt_lg[start:start + size]
                if len(data) != e.file_size and not is_single:
                    raise RuntimeError("Trozo con tamaño distinto: " + e.filename)
                crc = zlib.crc32(data) & 0xFFFFFFFF
                same = (crc == e.CRC) if not cmds_lg else (data == self.zobb.read(e))
                total_ok += same
                mdata = bytes(self.molde[lg][start:start + len(data)])
                mname = hashlib.sha1(mdata).hexdigest()[:16]
                moldes[mname] = mdata
                entries.append((e.filename, len(data), crc))
                body.append("F\t%s\t%d\t%08x\t%s" % (e.filename, len(data), crc, mname))
                if cmds_lg:
                    end_pos = start + len(data)
                    for c in cmds_lg:
                        if c[0] >= end_pos:
                            break
                        a, b = max(c[0], start), min(c[0] + c[1], end_pos)
                        if a >= b:
                            continue
                        skip = 0
                        if (a, b) != (c[0], c[0] + c[1]):
                            d = a - c[0]
                            if c[5] == "copy":
                                c2 = (a - start, b - a, c[2], c[3] + d, b - a, "copy", 0, 0)
                            else:
                                c2 = (a - start, b - a) + c[2:]
                                skip = d
                        else:
                            c2 = (c[0] - start,) + c[1:]
                        line = "C\t%d\t%d\t%s\t%d\t%d\t%s\t%d\t%d" % c2
                        if skip:
                            line += "\t%d" % skip
                        body.append(line)
            done_lg += 1
        log("Entradas idénticas a la compilación original: %d de %d" % (total_ok, len(self.entries)))
        mid = hashlib.sha1("\n".join(body).encode()).hexdigest()[:12]
        manifest = "# Manifiesto APK genérica Leap of Fate (tools/generica/make_generic.py)\nV\t%s\n" % mid + "\n".join(body) + "\n"
        log("Manifiesto %s: %d órdenes, %d fuentes, %d bancos FMOD" % (mid, sum(len(v) for v in self.cmds.values()), len(self.srcs), len(BANKS)))
        return manifest, moldes, entries


def check_apk_clean(apk):
    """La APK base (sin la OBB) no debe llevar texturas, audio, fuentes, bancos FMOD ni vídeos del juego."""
    d = tempfile.mkdtemp(prefix="apk_")
    with zipfile.ZipFile(apk) as z:
        all_names = z.namelist()
        bad_media = [n for n in all_names if n.lower().endswith((".bank", ".mp4", ".avi"))]
        if bad_media:
            raise RuntimeError("ERROR: la APK base contiene medios con copyright: %r" % bad_media)
        names = [n for n in all_names if n.startswith("assets/bin/Data/") and "/Managed/" not in n]
        for n in names:
            z.extract(n, d)
    env = UnityPy.load(os.path.join(d, "assets/bin/Data"))
    found = []
    for o in env.objects:
        if o.type.name in ("Texture2D", "AudioClip", "Font"):
            try:
                found.append("%s %s" % (o.type.name, o.read().m_Name))
            except Exception:
                found.append(o.type.name)
    log("Archivos de datos dentro de la APK:", ", ".join(os.path.basename(n) for n in names))
    log("Texturas/audio/fuentes dentro de la APK:", found or "ninguna")
    log("Bancos FMOD / vídeos dentro de la APK: ninguno")
    return found


def main():
    apk, obb, out = sys.argv[1:4]
    variants = [a.split("=", 1) for a in sys.argv[4:]]
    in_apk = check_apk_clean(apk)
    desc = {}
    vt = os.path.join(os.path.dirname(os.path.abspath(__file__)), "variants.txt")
    for line in open(vt, encoding="utf-8"):
        if line.strip() and not line.startswith("#"):
            p = line.rstrip("\n").split("\t")
            desc[p[0]] = line.rstrip("\n")
    manifests, moldes, ref_entries, reports = {}, {}, None, []
    for name, data in variants:
        log("=== Variante", name)
        copy = Copy(data)
        stex, stex_lower, saud, sfonts = index_copy(copy)
        g = Gen(obb, copy)
        log("Texturas…")
        g.textures(stex, stex_lower)
        log("Audio…")
        g.audio(saud)
        log("Fuentes…")
        g.fonts(sfonts)
        log("Resumen:", dict(g.report))
        log("Elementos propios del port o que se quedan en el molde (%d):" % len(g.port_items))
        for p in g.port_items[:40]:
            log("  ", p)
        stex.clear()
        stex_lower.clear()
        man, mol, entries = g.write()
        if ref_entries is None:
            ref_entries = entries
        elif entries != ref_entries:
            raise RuntimeError("La variante %s produce una OBB distinta" % name)
        manifests[name] = man
        moldes.update(mol)
        reports.append("%s: %r\nPropios/molde:\n%s\n" % (name, dict(g.report), "\n".join(g.port_items)))
    with zipfile.ZipFile(apk) as zi, zipfile.ZipFile(out, "w") as zo:
        for it in zi.infolist():
            if it.filename.startswith("META-INF/"):
                continue
            zo.writestr(it, zi.read(it), compress_type=it.compress_type)
        zo.writestr("assets/lof/variants.txt", "\n".join(desc[n] for n, _ in variants) + "\n", compress_type=zipfile.ZIP_DEFLATED)
        for name, man in manifests.items():
            zo.writestr("assets/lof/manifest-%s.txt" % name, man, compress_type=zipfile.ZIP_DEFLATED)
        for name, data in moldes.items():
            zi2 = zipfile.ZipInfo("assets/lof/molde/" + name, (2020, 1, 1, 0, 0, 0))
            zo.writestr(zi2, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
    log("APK genérica:", out, "moldes:", len(moldes), "MB molde sin comprimir:", sum(map(len, moldes.values())) >> 20)
    with open(os.path.join(os.path.dirname(os.path.abspath(out)), "informe-generica.txt"), "w", encoding="utf-8") as f:
        f.write("En la APK: %r\n\n%s" % (in_apk, "\n".join(reports)))


if __name__ == "__main__":
    main()
