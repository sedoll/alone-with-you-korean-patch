#!/usr/bin/env python3
"""
Alone With You - Korean Localization Patch Builder & Patcher
Applies Korean translations (translations/ko_kr.json) and a custom TTF font
(default: fonts/NanumGoDigANiGoGoDing.ttf) to GameMaker data.win without
distributing any original game assets.

Also supports exporting a self-contained binary patch bundle (`patch_bundle.bin`)
that can be applied on Windows via PowerShell (`install.bat`) with zero Python
dependencies.
"""

import argparse
import io
import json
import os
import shutil
import struct
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

# Target fonts to replace with Korean-capable bitmap atlases.
# Groups share a single rendered atlas + TPAG when they represent identical sizes.
# (font_names, pixel_size, stroke_width)
FONT_SPECS = [
    (["font_diag"], 42, 0),
    (["font_diag_bold"], 42, 1),
    (["font_menus"], 42, 0),
    (["font_titles"], 34, 0),
    (["font_credits"], 50, 0),
    (["font_dayTitle"], 68, 1),
    (["font_diag_mobile", "font_diag_vita"], 22, 0),
    (["font_titles_mobile", "font_titles_vita"], 19, 0),
    (["font_credits_mobile", "font_credits_vita"], 30, 0),
    (["font_dayTitle_mobile", "font_dayTitle_vita"], 28, 1),
]

# Strings that must NEVER be replaced via English-text matching because they
# collide with internal engine/platform identifiers in other scripts.
EXCLUDED_ENGLISH = {
    "Switch",
}


def read_cstr(data: bytes, ptr: int) -> str:
    if ptr <= 0 or ptr >= len(data):
        return ""
    end = data.find(b"\x00", ptr)
    if end == -1:
        return ""
    return data[ptr:end].decode("utf-8", "replace")


def parse_chunks(data: bytes) -> dict:
    if data[:4] != b"FORM":
        raise ValueError("Not a valid GameMaker FORM/data.win file.")
    chunks = {}
    pos = 8
    while pos + 8 <= len(data):
        cn, cs = struct.unpack_from("<4sI", data, pos)
        chunks[cn.decode("ascii", "replace")] = (pos, cs)
        pos += 8 + cs
    return chunks


def render_font_atlas(font_path: str, pixel_size: int, stroke_width: int, chars: list):
    pil_font = ImageFont.truetype(font_path, pixel_size)
    ascent, descent = pil_font.getmetrics()
    # Add small vertical room for stroke + handwriting ascenders/descenders
    pad_y = stroke_width + 2
    line_h = ascent + descent + pad_y * 2

    # Measure all glyphs first
    measured = []
    for ch in chars:
        code = ord(ch)
        adv = max(1, int(round(pil_font.getlength(ch))) + stroke_width + 1)
        if ch == " ":
            measured.append((code, ch, adv, line_h, adv, 0, True))
            continue
        bbox = pil_font.getbbox(ch, stroke_width=stroke_width)
        if bbox is None:
            measured.append((code, ch, adv, line_h, adv, 0, True))
        else:
            x0, y0, x1, y1 = bbox
            gw = max(1, x1 - x0)
            gh = line_h
            measured.append((code, ch, gw, gh, adv, x0, False))

    # Pick smallest power-of-two texture size that fits all glyphs cleanly
    pad = 2
    candidates = [
        (1024, 1024),
        (2048, 1024),
        (2048, 2048),
        (4096, 2048),
        (4096, 4096),
    ]
    chosen = None
    for aw, ah in candidates:
        cx, cy, row_h = pad, pad, 0
        positions = []
        ok = True
        for code, ch, gw, gh, adv, x0, is_space in measured:
            if cx + gw + pad > aw:
                cx = pad
                cy += row_h + pad
                row_h = 0
            if cy + gh + pad > ah:
                ok = False
                break
            positions.append((code, ch, cx, cy, gw, gh, adv, x0, is_space))
            cx += gw + pad
            row_h = max(row_h, gh)
        if ok:
            chosen = (aw, ah, positions)
            break

    if chosen is None:
        raise RuntimeError(f"Font size {pixel_size} with {len(chars)} glyphs exceeds 4096x4096!")

    aw, ah, positions = chosen
    img = Image.new("RGBA", (aw, ah), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    glyphs = []
    for code, ch, gx, gy, gw, gh, adv, x0, is_space in positions:
        if not is_space:
            draw.text(
                (gx - x0, gy + pad_y),
                ch,
                font=pil_font,
                fill=(255, 255, 255, 255),
                stroke_width=stroke_width,
                stroke_fill=(255, 255, 255, 255) if stroke_width > 0 else None,
            )
        # Clamp signed i16 offset safely
        goff = max(-32768, min(32767, int(x0)))
        glyphs.append((code, gx, gy, gw, gh, adv, goff))

    buf = io.BytesIO()
    img.save(buf, "PNG", optimize=True)
    png_bytes = buf.getvalue()
    return {
        "width": aw,
        "height": ah,
        "ascent": ascent + pad_y,
        "line_height": line_h,
        "glyphs": glyphs,
        "png": png_bytes,
    }


def load_translations(path: str) -> dict:
    with open(path, "r", encoding="utf-8") as f:
        raw = json.load(f)
    # Supports either:
    # 1) {"entries": [{"en": ..., "ko": ...}, ...]} or
    # 2) {"English string": "Korean string", ...}
    if isinstance(raw, dict) and "by_english" in raw:
        return raw["by_english"]
    if isinstance(raw, dict):
        return raw
    raise ValueError("Unsupported translation JSON structure.")


def collect_charset(translations: dict) -> list:
    # Include printable ASCII (32..126) plus every character actually used
    # in the Korean translation dictionary (guarantees 0 missing glyphs).
    chars = set(chr(c) for c in range(32, 127))
    for ko in translations.values():
        for ch in ko:
            code = ord(ch)
            if code >= 32 and code <= 0xFFFF:
                chars.add(ch)
    return sorted(chars, key=ord)


def build_atlases(font_path: str, translations: dict) -> list:
    chars = collect_charset(translations)
    print(f"Charset size: {len(chars)} unique characters")
    atlases = []
    for font_names, px_size, stroke in FONT_SPECS:
        print(f"Rendering {font_names} (size={px_size}, stroke={stroke})...")
        atlas = render_font_atlas(font_path, px_size, stroke, chars)
        atlas["font_names"] = font_names
        print(
            f"  -> {atlas['width']}x{atlas['height']} PNG ({len(atlas['png']):,} bytes), "
            f"{len(atlas['glyphs'])} glyphs, line_h={atlas['line_height']}"
        )
        atlases.append(atlas)
    return atlases


def export_bundle(bundle_path: str, translations: dict, atlases: list):
    """
    Binary format 'AWYK' v1:
      magic: 4 bytes b'AWYK'
      version: u32 = 1
      tr_json_len: u32 + UTF-8 JSON of {"English": "Korean"}
      atlas_count: u32
      For each atlas:
        name_count: u32 + [u16 len + ascii name]*
        width: u16, height: u16, ascent: u32, line_height: u32
        glyph_count: u32 + glyph_count * 14 bytes (<HHHHHHh: ch,x,y,w,h,shift,off)
        png_len: u32 + png_bytes
    """
    tr_bytes = json.dumps(translations, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    out = bytearray()
    out.extend(b"AWYK")
    out.extend(struct.pack("<II", 1, len(tr_bytes)))
    out.extend(tr_bytes)
    out.extend(struct.pack("<I", len(atlases)))
    for a in atlases:
        out.extend(struct.pack("<I", len(a["font_names"])))
        for fn in a["font_names"]:
            b = fn.encode("ascii")
            out.extend(struct.pack("<H", len(b)))
            out.extend(b)
        out.extend(struct.pack("<HHII", a["width"], a["height"], a["ascent"], a["line_height"]))
        glyphs = a["glyphs"]
        out.extend(struct.pack("<I", len(glyphs)))
        for ch, gx, gy, gw, gh, shift, goff in glyphs:
            out.extend(struct.pack("<HHHHHHh", ch, gx, gy, gw, gh, shift, goff))
        out.extend(struct.pack("<I", len(a["png"])))
        out.extend(a["png"])

    Path(bundle_path).parent.mkdir(parents=True, exist_ok=True)
    with open(bundle_path, "wb") as f:
        f.write(out)
    print(f"Exported standalone bundle -> {bundle_path} ({len(out):,} bytes)")


def apply_patch_to_data_win(orig: bytes, translations: dict, atlases: list) -> bytes:
    chunks = parse_chunks(orig)
    strg_hdr, strg_sz = chunks["STRG"]
    strg_off = strg_hdr + 8
    strg_cnt = struct.unpack_from("<I", orig, strg_off)[0]
    strg_ptrs = list(struct.unpack_from(f"<{strg_cnt}I", orig, strg_off + 4))

    # Map existing STRG indices -> English text
    matched = {}
    for sidx, sp in enumerate(strg_ptrs):
        slen = struct.unpack_from("<I", orig, sp)[0]
        en = orig[sp + 4 : sp + 4 + slen].decode("utf-8", "replace")
        if en in EXCLUDED_ENGLISH:
            continue
        ko = translations.get(en)
        if ko is not None and ko != en:
            matched[sidx] = ko

    print(f"Matched {len(matched)} / {len(translations)} translated strings in data.win STRG")

    # Keep prefix [0 .. strg_hdr] at exact original chunk order & offsets!
    prefix = bytearray(orig[:strg_hdr])
    strg_body = bytearray(orig[strg_off : strg_off + strg_sz])
    while len(strg_body) % 4 != 0:
        strg_body.append(0)

    # 1. Append translated strings to STRG and update strg_ptrs + UILR
    old_to_new_cstr = {}
    for sidx, ko in matched.items():
        old_cstr_ptr = strg_ptrs[sidx] + 4
        new_sp = strg_off + len(strg_body)
        enc = ko.encode("utf-8")
        strg_body.extend(struct.pack("<I", len(enc)))
        strg_body.extend(enc)
        strg_body.append(0)
        while len(strg_body) % 4 != 0:
            strg_body.append(0)
        struct.pack_into("<I", strg_body, 4 + sidx * 4, new_sp)
        old_to_new_cstr[old_cstr_ptr] = new_sp + 4

    # Update UILR text string pointers in-place
    if "UILR" in chunks:
        uilr_hdr, uilr_sz = chunks["UILR"]
        uilr_patched = 0
        for off in range(uilr_hdr + 8, uilr_hdr + 8 + uilr_sz - 3, 4):
            val = struct.unpack_from("<I", prefix, off)[0]
            if val in old_to_new_cstr:
                struct.pack_into("<I", prefix, off, old_to_new_cstr[val])
                uilr_patched += 1
        print(f"Updated {uilr_patched} UILR text pointers")

    # 2. Parse existing FONT chunk and map font_name -> font_index
    font_hdr, font_sz = chunks["FONT"]
    font_off = font_hdr + 8
    font_cnt = struct.unpack_from("<I", orig, font_off)[0]
    font_ptrs = list(struct.unpack_from(f"<{font_cnt}I", orig, font_off + 4))
    font_name_to_idx = {}
    for fi, fp in enumerate(font_ptrs):
        name_ptr = struct.unpack_from("<I", orig, fp)[0]
        font_name_to_idx[read_cstr(orig, name_ptr)] = fi

    # Read TXTR count so we know new texture indices
    txtr_hdr, txtr_sz = chunks["TXTR"]
    txtr_off = txtr_hdr + 8
    old_tcnt = struct.unpack_from("<I", orig, txtr_off)[0]
    old_tptrs = list(struct.unpack_from(f"<{old_tcnt}I", orig, txtr_off + 4))

    # Append expanded FONT records & update TPAG in-place
    new_textures = []  # list of (png_bytes, w, h, tex_id)
    updated_tpag = set()
    fonts_patched = 0

    for atlas in atlases:
        tex_id = old_tcnt + len(new_textures)
        aw, ah = atlas["width"], atlas["height"]
        ascent, line_h = atlas["ascent"], atlas["line_height"]
        glyphs = atlas["glyphs"]
        min_ch = min(g[0] for g in glyphs)
        max_ch = max(g[0] for g in glyphs)
        used = False

        for fname in atlas["font_names"]:
            if fname not in font_name_to_idx:
                print(f"  [WARN] Font {fname!r} not found in data.win, skipping")
                continue
            used = True
            fi = font_name_to_idx[fname]
            old_fp = font_ptrs[fi]
            tpag_ptr = struct.unpack_from("<I", orig, old_fp + 28)[0]

            if tpag_ptr not in updated_tpag:
                struct.pack_into("<11H", prefix, tpag_ptr, 0, 0, aw, ah, 0, 0, aw, ah, aw, ah, tex_id)
                updated_tpag.add(tpag_ptr)

            while len(strg_body) % 4 != 0:
                strg_body.append(0)
            new_fp = strg_off + len(strg_body)
            struct.pack_into("<I", prefix, font_off + 4 + fi * 4, new_fp)

            hdr60 = bytearray(orig[old_fp : old_fp + 60])
            struct.pack_into("<H", hdr60, 20, min_ch)
            struct.pack_into("<I", hdr60, 24, max_ch)
            struct.pack_into("<I", hdr60, 44, ascent)
            struct.pack_into("<I", hdr60, 52, line_h)
            struct.pack_into("<I", hdr60, 56, len(glyphs))
            strg_body.extend(hdr60)

            gtable_pos = len(strg_body)
            strg_body.extend(b"\x00" * (4 * len(glyphs)))
            for gi, (ch, gx, gy, gw, gh, shift, goff) in enumerate(glyphs):
                g_abs = strg_off + len(strg_body)
                struct.pack_into("<I", strg_body, gtable_pos + gi * 4, g_abs)
                strg_body.extend(struct.pack("<HHHHHHhHH", ch, gx, gy, gw, gh, shift, goff, 0, 0))
            while len(strg_body) % 4 != 0:
                strg_body.append(0)
            fonts_patched += 1

        if used:
            new_textures.append((atlas["png"], aw, ah, tex_id))

    print(f"Patched {fonts_patched} FONT entries across {len(new_textures)} new texture pages")

    # 3. Update TGIN 'default' texture group to register our new texture IDs
    tgin_hdr, tgin_sz = chunks["TGIN"]
    tgin_off = tgin_hdr + 8
    tgin_ver, tgin_cnt = struct.unpack_from("<II", orig, tgin_off)
    tgin_ptrs = struct.unpack_from(f"<{tgin_cnt}I", orig, tgin_off + 8)
    default_tgin_ptr = None
    for tp in tgin_ptrs:
        tname = read_cstr(orig, struct.unpack_from("<I", orig, tp)[0])
        if tname == "default":
            default_tgin_ptr = tp
            break
    if default_tgin_ptr is None:
        raise RuntimeError("Could not find 'default' texture group in TGIN!")

    old_tlist_ptr = struct.unpack_from("<I", orig, default_tgin_ptr + 16)[0]
    old_tlist_cnt = struct.unpack_from("<I", orig, old_tlist_ptr)[0]
    old_tlist_items = list(struct.unpack_from(f"<{old_tlist_cnt}I", orig, old_tlist_ptr + 4))
    new_tlist_items = old_tlist_items + [t[3] for t in new_textures]

    while len(strg_body) % 4 != 0:
        strg_body.append(0)
    new_tlist_abs = strg_off + len(strg_body)
    struct.pack_into("<I", prefix, default_tgin_ptr + 16, new_tlist_abs)
    strg_body.extend(struct.pack("<I", len(new_tlist_items)))
    strg_body.extend(struct.pack(f"<{len(new_tlist_items)}I", *new_tlist_items))

    while len(strg_body) % 16 != 0:
        strg_body.append(0)
    new_strg_chunk = b"STRG" + struct.pack("<I", len(strg_body)) + bytes(strg_body)

    # 4. Rebuild TXTR chunk with original textures + new PNG font atlases
    new_txtr_hdr = strg_hdr + len(new_strg_chunk)
    new_txtr_off = new_txtr_hdr + 8
    new_tcnt = old_tcnt + len(new_textures)

    txtr_body = bytearray()
    txtr_body.extend(struct.pack("<I", new_tcnt))
    txtr_body.extend(b"\x00" * (4 * new_tcnt))

    entry_offsets = []
    old_entries = []
    for ti in range(old_tcnt):
        entry_offsets.append(new_txtr_off + len(txtr_body))
        e = struct.unpack_from("<7I", orig, old_tptrs[ti])
        old_entries.append(e)
        txtr_body.extend(struct.pack("<7I", *e))

    for idx_offset, (png_bytes, aw, ah, tex_id) in enumerate(new_textures):
        entry_offsets.append(new_txtr_off + len(txtr_body))
        grp_idx = old_tlist_cnt + idx_offset
        txtr_body.extend(struct.pack("<7I", 0, 0, len(png_bytes), aw, ah, grp_idx, 0))

    for ti, eo in enumerate(entry_offsets):
        struct.pack_into("<I", txtr_body, 4 + ti * 4, eo)

    def align128(b: bytearray, base_off: int):
        rem = (base_off + len(b)) % 128
        if rem != 0:
            b.extend(b"\x00" * (128 - rem))

    for ti, e in enumerate(old_entries):
        scaled, mips, sz, w, h, idx, old_dptr = e
        align128(txtr_body, new_txtr_off)
        new_dptr = new_txtr_off + len(txtr_body)
        struct.pack_into("<I", txtr_body, entry_offsets[ti] - new_txtr_off + 24, new_dptr)
        txtr_body.extend(orig[old_dptr : old_dptr + sz])

    for i_new, (png_bytes, aw, ah, tex_id) in enumerate(new_textures):
        align128(txtr_body, new_txtr_off)
        new_dptr = new_txtr_off + len(txtr_body)
        ti = old_tcnt + i_new
        struct.pack_into("<I", txtr_body, entry_offsets[ti] - new_txtr_off + 24, new_dptr)
        txtr_body.extend(png_bytes)

    while len(txtr_body) % 16 != 0:
        txtr_body.append(0)
    new_txtr_chunk = b"TXTR" + struct.pack("<I", len(txtr_body)) + bytes(txtr_body)

    # 5. Relocate AUDO chunk
    audo_hdr, audo_sz = chunks["AUDO"]
    new_audo_hdr = new_txtr_hdr + len(new_txtr_chunk)
    delta_audo = new_audo_hdr - audo_hdr
    audo_body = bytearray(orig[audo_hdr + 8 : audo_hdr + 8 + audo_sz])
    acnt = struct.unpack_from("<I", audo_body, 0)[0]
    for ai in range(acnt):
        old_ap = struct.unpack_from("<I", audo_body, 4 + ai * 4)[0]
        struct.pack_into("<I", audo_body, 4 + ai * 4, old_ap + delta_audo)
    new_audo_chunk = b"AUDO" + struct.pack("<I", len(audo_body)) + bytes(audo_body)

    final = bytearray()
    final.extend(prefix)
    final.extend(new_strg_chunk)
    final.extend(new_txtr_chunk)
    final.extend(new_audo_chunk)
    struct.pack_into("<I", final, 4, len(final) - 8)
    return bytes(final)


def main():
    parser = argparse.ArgumentParser(description="Alone With You Korean Patch Builder")
    parser.add_argument("--data-win", help="Path to original data.win to patch")
    parser.add_argument("--out", help="Output path for patched data.win (defaults to overwriting --data-win after creating .bak)")
    parser.add_argument("--translations", default="translations/ko_kr.json", help="Path to ko_kr.json")
    parser.add_argument("--font", default="fonts/NanumGoDigANiGoGoDing.ttf", help="Path to TTF font file")
    parser.add_argument("--export-bundle", help="Optional path to write standalone patch_bundle.bin for install.bat")
    args = parser.parse_args()

    translations = load_translations(args.translations)
    atlases = build_atlases(args.font, translations)

    if args.export_bundle:
        export_bundle(args.export_bundle, translations, atlases)

    if args.data_win:
        src = Path(args.data_win)
        out_path = Path(args.out) if args.out else src
        if out_path.resolve() == src.resolve():
            bak = src.with_suffix(".win.bak")
            if not bak.exists():
                shutil.copy2(src, bak)
                print(f"Created backup: {bak}")
            orig = bak.read_bytes()
        else:
            orig = src.read_bytes()

        patched = apply_patch_to_data_win(orig, translations, atlases)
        out_path.write_bytes(patched)
        print(f"Wrote patched data.win -> {out_path} ({len(patched):,} bytes)")


if __name__ == "__main__":
    main()
