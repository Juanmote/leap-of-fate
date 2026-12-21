#!/usr/bin/env python3
"""
Fix duplicate YAML fileIDs emitted by AssetRipper in Unity .prefab / .unity files.

Unity 2021.3 silently refuses to import prefabs that contain two YAML documents
with the same `&<fileID>` anchor, causing Resources.Load("Panels/...") to return
null at runtime (e.g. Panel_ControlsSettingsForController, Panel_Level, etc.).

This script renames every duplicate anchor (2nd+ occurrence) to a unique fileID
and remaps its owner GameObject / Transform hierarchy references accurately.
"""
import glob
import os
import re
import sys
from collections import Counter


HDR_RE = re.compile(r"^--- !u!(\d+) &(-?\d+)", re.M)
GO_REF_RE = re.compile(r"m_GameObject:\s*\{fileID:\s*(-?\d+)\}")
FATHER_RE = re.compile(r"m_Father:\s*\{fileID:\s*(-?\d+)\}")


def extract_children_ids(block: str) -> list[str]:
    m = re.search(r"m_Children:\s*\n((?:\s*-\s*\{fileID:\s*-?\d+\}\s*\n)+)", block)
    if not m:
        return []
    return re.findall(r"\{fileID:\s*(-?\d+)\}", m.group(1))


def extract_component_ids(block: str) -> list[str]:
    m = re.search(r"m_Component:\s*\n((?:\s*-\s*(?:component:\s*)?(?:\d+:\s*)?\{fileID:\s*-?\d+\}\s*\n)+)", block)
    if not m:
        return []
    return re.findall(r"\{fileID:\s*(-?\d+)\}", m.group(1))


def replace_first_in_section(block: str, old_id: str, new_id: str, occurrence: int = 1) -> str:
    needle = f"{{fileID: {old_id}}}"
    repl = f"{{fileID: {new_id}}}"
    idx = -1
    start = 0
    for _ in range(occurrence):
        idx = block.find(needle, start)
        if idx == -1:
            return block
        start = idx + len(needle)
    return block[:idx] + repl + block[idx + len(needle):]


def fix_file(path: str) -> int:
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        txt = f.read()
    if not txt.startswith("%YAML"):
        return 0

    parts = re.split(r"(?=^--- !u!)", txt, flags=re.M)
    header = parts[0]
    blocks = parts[1:]

    block_info = []
    all_ids = set()
    for i, b in enumerate(blocks):
        m = HDR_RE.match(b)
        if m:
            cls, fid = m.group(1), m.group(2)
            block_info.append([i, cls, fid])
            all_ids.add(fid)
        else:
            block_info.append([i, None, None])

    counts = Counter(info[2] for info in block_info if info[2] is not None)
    dups = {fid for fid, cnt in counts.items() if cnt > 1}
    if not dups:
        return 0

    # Map id -> list of block indices (for non-dup lookups)
    id_to_indices: dict[str, list[int]] = {}
    for idx, cls, fid in block_info:
        if fid is not None:
            id_to_indices.setdefault(fid, []).append(idx)

    next_id = 990000001
    def alloc_id() -> str:
        nonlocal next_id
        while str(next_id) in all_ids:
            next_id += 1
        val = str(next_id)
        all_ids.add(val)
        next_id += 1
        return val

    # Build lightweight GO name + Transform parent lookup for semantic MonoBehaviour ref disambiguation
    go_name: dict[str, str] = {}
    tr_to_go: dict[str, str] = {}
    go_to_tr: dict[str, str] = {}
    tr_father: dict[str, str] = {}
    for bi, cls, fid in block_info:
        if fid is None:
            continue
        b = blocks[bi]
        if cls == "1":
            nm = re.search(r"m_Name:\s*([^\n]+)", b)
            go_name[fid] = nm.group(1).strip() if nm else ""
        elif cls == "4":
            gm = GO_REF_RE.search(b)
            fm = FATHER_RE.search(b)
            if gm:
                tr_to_go[fid] = gm.group(1)
                go_to_tr[gm.group(1)] = fid
            if fm:
                tr_father[fid] = fm.group(1)

    def is_descendant_go(child_go: str, ancestor_go: str) -> bool:
        if not child_go or not ancestor_go:
            return False
        if child_go == ancestor_go:
            return True
        cur = go_to_tr.get(child_go, "0")
        anc_tr = go_to_tr.get(ancestor_go, "")
        for _ in range(32):
            if cur == "0" or cur not in tr_father:
                return False
            fat = tr_father[cur]
            if fat == anc_tr:
                return True
            cur = fat
        return False

    def field_score(field_name: str, def_bi: int, ref_go: str) -> int:
        b = blocks[def_bi]
        gm = GO_REF_RE.search(b)
        def_go = gm.group(1) if gm else (block_info[def_bi][2] if block_info[def_bi][1] == "1" else "")
        dname = go_name.get(def_go, "").lower()
        fname = field_name.lower()
        score = 0
        if is_descendant_go(def_go, ref_go):
            score += 100
        # Token match between field name and target GameObject name (e.g. scaleTweenPlayer <-> Tween_BackToFull,
        # myPowerSelectedCircleUnder <-> selectionCircleUnder, fxEnergyLineEndDummy <-> Dummy_End)
        for tok in re.findall(r"[a-z]{3,}", re.sub(r"([a-z])([A-Z])", r"\1_\2", field_name).lower()):
            if tok in dname:
                score += 15
        # Extra check for UIPlayTween fields vs UIButton fields
        if "tween" in fname and "tweenTarget:" in b:
            score += 50
        if "button" in fname and "hover:" in b and "pressed:" in b:
            score += 50
        return score

    fixed_count = 0
    for old_id in sorted(dups):
        indices = list(id_to_indices[old_id])
        occ_id_map: list[tuple[int, str]] = [(indices[0], old_id)]
        # Keep the first block as old_id; rename 2nd, 3rd, ...
        for dup_rank, bi in enumerate(indices[1:], start=2):
            cls = block_info[bi][1]
            new_id = alloc_id()
            occ_id_map.append((bi, new_id))
            # 1. Rename this block's header anchor
            blocks[bi] = re.sub(
                r"^(--- !u!\d+ &)" + re.escape(old_id) + r"\b",
                r"\g<1>" + new_id,
                blocks[bi],
                count=1,
            )
            block_info[bi][2] = new_id
            id_to_indices.setdefault(new_id, []).append(bi)

            if cls == "1":
                # Duplicate GameObject: update m_GameObject in every component owned by this GO
                comp_ids = extract_component_ids(blocks[bi])
                for cid in comp_ids:
                    for cbi in id_to_indices.get(cid, []):
                        blocks[cbi] = re.sub(
                            r"(m_GameObject:\s*\{fileID:\s*)" + re.escape(old_id) + r"(\})",
                            r"\g<1>" + new_id + r"\g<2>",
                            blocks[cbi],
                        )
            else:
                # Component (Transform or MonoBehaviour or Renderer, etc.)
                go_m = GO_REF_RE.search(blocks[bi])
                if go_m:
                    go_id = go_m.group(1)
                    for gbi in id_to_indices.get(go_id, []):
                        blocks[gbi] = replace_first_in_section(blocks[gbi], old_id, new_id, occurrence=1)

                if cls == "4":
                    # Transform: update m_Father on its children, and m_Children on its father
                    for child_id in extract_children_ids(blocks[bi]):
                        for cbi in id_to_indices.get(child_id, []):
                            blocks[cbi] = re.sub(
                                r"(m_Father:\s*\{fileID:\s*)" + re.escape(old_id) + r"(\})",
                                r"\g<1>" + new_id + r"\g<2>",
                                blocks[cbi],
                            )
                    fat_m = FATHER_RE.search(blocks[bi])
                    if fat_m and fat_m.group(1) != "0":
                        fat_id = fat_m.group(1)
                        # Check if first occurrence of old_id has the same father
                        first_bi = indices[0]
                        first_fat = FATHER_RE.search(blocks[first_bi])
                        same_father = first_fat is not None and first_fat.group(1) == fat_id
                        occ = dup_rank if same_father else 1
                        for fbi in id_to_indices.get(fat_id, []):
                            blocks[fbi] = replace_first_in_section(blocks[fbi], old_id, new_id, occurrence=occ)

            fixed_count += 1

        # 2. Disambiguate MonoBehaviour serialized field references pointing to old_id
        needle = f"{{fileID: {old_id}}}"
        field_re = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*):\s*\{fileID:\s*" + re.escape(old_id) + r"\}(\s*)$", re.M)
        skip_fields = {"m_GameObject", "m_Father", "m_PrefabParentObject", "m_PrefabInternal", "m_RootGameObject"}
        for rbi, rcls, _ in block_info:
            if rcls != "114" or needle not in blocks[rbi]:
                continue
            rgm = GO_REF_RE.search(blocks[rbi])
            ref_go = rgm.group(1) if rgm else ""

            def _remap_field(m: re.Match) -> str:
                indent, fname, tail = m.group(1), m.group(2), m.group(3)
                if fname in skip_fields:
                    return m.group(0)
                best_id = old_id
                best_sc = field_score(fname, occ_id_map[0][0], ref_go)
                for dbi, did in occ_id_map[1:]:
                    sc = field_score(fname, dbi, ref_go)
                    if sc > best_sc:
                        best_sc = sc
                        best_id = did
                if best_id != old_id:
                    return f"{indent}{fname}: {{fileID: {best_id}}}{tail}"
                return m.group(0)

            blocks[rbi] = field_re.sub(_remap_field, blocks[rbi])

    new_txt = header + "".join(blocks)
    if new_txt != txt:
        with open(path, "w", encoding="utf-8") as f:
            f.write(new_txt)
    return fixed_count


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: fix_duplicate_fileids.py <Assets_dir>")
        return 1
    assets_dir = sys.argv[1]
    total_files = 0
    total_fixed = 0
    for ext in ("*.prefab", "*.unity"):
        for p in sorted(glob.glob(os.path.join(assets_dir, "**", ext), recursive=True)):
            n = fix_file(p)
            if n > 0:
                total_files += 1
                total_fixed += n
                print(f"[LOF-YAML] Fixed {n} duplicate fileID(s) in {os.path.relpath(p, assets_dir)}")
    print(f"[LOF-YAML] Total: {total_fixed} duplicate fileID(s) fixed across {total_files} file(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
