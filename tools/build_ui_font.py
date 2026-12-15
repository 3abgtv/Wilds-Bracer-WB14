"""Build subsetted OFL 1.1 Noto Sans SC UI font (WB14UI-v1.ttf) covering 100% of WB14 text."""
from __future__ import annotations

import json
import shutil
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

WB14_ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = WB14_ROOT / "src"
FONTS_OUT = WB14_ROOT / "assets" / "fonts"
SOURCE_VF = Path(r"C:\Windows\Fonts\NotoSansSC-VF.ttf")
OFL_SRC = WB14_ROOT / "assets" / "wp03" / "reframework" / "fonts" / "LongSwordBoostUI-OFL.txt"

EXTRA_SYMBOLS = (
    "无双连斩／疾走居合"
    "△×□○—·•【】（）「」『』：；，。！？、％＋－×÷ⅠⅡⅢⅣⅤⅥ…"
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
)


def collect_codepoints() -> set[int]:
    cps: set[int] = set(range(0x20, 0x7F))
    for ch in EXTRA_SYMBOLS:
        cps.add(ord(ch))
    for path in sorted(SRC_DIR.rglob("*.lua")):
        # Hosted engines ship their own LongSwordBoostUI/ChargeBladeUI fonts
        if "engines" in path.parts:
            continue
        text = path.read_text(encoding="utf-8")
        for ch in text:
            o = ord(ch)
            if o >= 0x20 and o != 0x7F:
                cps.add(o)
    # Also scan build.py strings if any UI text appears there
    build_py = WB14_ROOT / "build.py"
    if build_py.is_file():
        for ch in build_py.read_text(encoding="utf-8"):
            o = ord(ch)
            if o >= 0x20 and o != 0x7F:
                cps.add(o)
    return cps


def build_font() -> dict:
    assert SOURCE_VF.is_file(), f"Missing system font: {SOURCE_VF}"
    assert OFL_SRC.is_file(), f"Missing OFL license file: {OFL_SRC}"
    FONTS_OUT.mkdir(parents=True, exist_ok=True)

    cps = collect_codepoints()
    vf = TTFont(str(SOURCE_VF))
    static_font = instantiateVariableFont(vf, {"wght": 450})

    opts = subset.Options(
        hinting=True,
        desubroutinize=False,
        layout_features=["kern", "liga", "ccmp", "locl"],
        name_IDs=[0, 1, 2, 3, 4, 5, 6, 13, 14],
    )
    sub = subset.Subsetter(options=opts)
    sub.populate(unicodes=cps)
    sub.subset(static_font)

    out_ttf = FONTS_OUT / "WB14UI-v1.ttf"
    static_font.save(str(out_ttf))

    out_ofl = FONTS_OUT / "WB14UI-OFL.txt"
    shutil.copy2(OFL_SRC, out_ofl)

    # Verify generated cmap covers all CJK characters in WB14 sources
    verify = TTFont(str(out_ttf))
    cmap = verify.getBestCmap() or {}
    cjk_missing = [chr(cp) for cp in sorted(cps) if 0x4E00 <= cp <= 0x9FFF and cp not in cmap]
    assert not cjk_missing, f"Generated WB14UI-v1.ttf missing CJK glyphs: {cjk_missing}"

    report = {
        "ttf": str(out_ttf),
        "bytes": out_ttf.stat().st_size,
        "ofl": str(out_ofl),
        "requested_codepoints": len(cps),
        "glyph_count": len(verify.getGlyphOrder()),
        "cjk_covered": sum(1 for cp in cps if 0x4E00 <= cp <= 0x9FFF and cp in cmap),
    }
    return report


if __name__ == "__main__":
    print(json.dumps(build_font(), indent=2, ensure_ascii=False))
