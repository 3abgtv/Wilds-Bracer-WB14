"""Create clean distribution & quick-test release bundles for Wilds Bracer (WB14).

Reads (strictly read-only):
  - D:\\Download\\REFramework.zip (dinput8.dll + reframework_revision.txt)
  - E:\\SteamLibrary\\steamapps\\common\\MonsterHunterWilds\\reframework\\plugins\\reframework-d2d.dll
  - wb14/dist/WB14-Wp10-InsectGlaive-Fluffy.zip
  - wb14/dist/WB14-AllWeapons-Fluffy.zip

Outputs under wb14/dist/release/v<VERSION>-test/:
  1. 00-Prerequisites-REFramework-D2D.zip
  2. WB14-Wp10-InsectGlaive-Fluffy.zip
  3. WB14-AllWeapons-Fluffy.zip
  4. WB14-QuickTest-Bundle-v<VERSION>.zip
  5. SHA256SUMS.txt
  6. RELEASE_NOTES.md
"""
from __future__ import annotations

import hashlib
import shutil
import sys
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent.parent
if str(WB14_ROOT) not in sys.path:
    sys.path.insert(0, str(WB14_ROOT))

from build import DIST_DIR, VERSION, WEAPON_REGISTRY, build_target

REF_ZIP = Path(r"D:\Download\REFramework.zip")
D2D_DLL = Path(r"E:\SteamLibrary\steamapps\common\MonsterHunterWilds\reframework\plugins\reframework-d2d.dll")
EXPECTED_DINPUT8_SHA256 = "748d6543b45a5ddd6b2d5170d1ba16ed56219c7f0d52141797a95c3bda189e5f"

RE2_FW_CONFIG_PRESET = (
    "LooseFileLoader_Enabled=true\n"
    "LooseFileLoader_LogAccessedFiles=false\n"
    "LooseFileLoader_LogLooseFiles=false\n"
)

README_PREREQ = """Wilds Bracer (WB14) 前置环境安装说明 / Prerequisites Install Guide
=====================================================================

包含组件 / Included Components:
1. REFramework (dinput8.dll, build 2026-11-04 / rev f00d6bee503125180621a6666779499f9a30881d)
   SHA-256: 748d6543b45a5ddd6b2d5170d1ba16ed56219c7f0d52141797a95c3bda189e5f
   (修复旧版 2025-12-14 dinput8.dll 在大厅加载卡死 / LooseFileLoader 失效 / create_userdata 失败等问题)
2. REFramework-D2D (reframework/plugins/reframework-d2d.dll) — 用于绘制增幅能量 HUD
3. re2_fw_config.txt — 预启用 LooseFileLoader_Enabled=true

安装步骤 / Installation:
1. 确认游戏完全关闭（MonsterHunterWilds.exe 未运行）。
2. 将压缩包内的文件解压到《怪物猎人：荒野》游戏根目录（与 MonsterHunterWilds.exe 同级）。
   - 如果你已有自定义配置的 re2_fw_config.txt，可选择保留自己的配置，但请务必在游戏内按 Insert 打开 REFramework 菜单，确认勾选：
     LooseFileLoader -> Enable Loose File Loader
3. 随后再通过 Fluffy Mod Manager 安装 WB14-*.zip，或直接解压覆盖。

注意 / Notice:
- 切勿使用 2025-12-14 或更早版本的 dinput8.dll，否则会出现进大厅卡死或动作库不加载问题。
"""

README_QUICKTEST = f"""Wilds Bracer (WB14) v{VERSION} 一键测试整合包说明 / Quick Test Guide
========================================================================

本压缩包整合了【全部前置 + WB14 v{VERSION} 全武器平台（当前实装 Wp10 操虫棍）】，直接解压到《怪物猎人：荒野》游戏根目录即可开始测试。

【安装步骤】
1. 确认 MonsterHunterWilds.exe 已关闭。
2. 将本压缩包全部内容解压到游戏根目录（与 MonsterHunterWilds.exe 同级）。
   - 若你已有自定义 re2_fw_config.txt 并选择保留原文件，请在进游戏后按 Insert，确保 LooseFileLoader -> Enable Loose File Loader 已勾选。
3. 启动游戏，装备【操虫棍 (Insect Glaive)】进入训练场或任意可战斗区域。

【默认按键与机制（对齐 Beta 默认操作）】
- 原地开启 / 主动解除增幅：
  - 键鼠：G（可改键）
  - 手柄：L3 + R3（双摇杆同时按下）
- 增幅驱动技（Boosted Offset Spiral 增幅相杀螺旋斩）：
  - 键鼠：G + 左键 + 右键（Beta 默认组合），或单按 Z（可改键）
  - 手柄：RB + Y + B / R1 + △ + ○（兼容 L3 + R3 + Y + B）
- 螺旋斩后派生：
  - 轻攻击（左键 / Y / △）：虫斩连击（Kinsect Slash Combo，带多精华触发）
  - 重攻击（右键 / B / ○）：飞圆斩 / 强化斜斩
- 紧急动作复位：Backspace（可在菜单修改）
- 三灯 + 增幅中跳跃/空中攻击自动获得 1.20x 动作加速；连段中按增幅键可无缝激活不打断当前动作。

【菜单改键与设置】
- 进游戏后按 Insert 打开 REFramework 菜单 -> Script Generated UI -> 增幅护腕全武器平台 (WB14) -> 按键设置 / Controls。
- 支持交互式重新绑定热键、开关键鼠组合键、切换手柄组合预设，修改后自动保存到 wb14_all_config.json。

【日志排查】
- 若出现 HUD 未显示或动作异常，请检查游戏根目录的 re2_framework_log.txt 以及 reframework/data/wb14_all_status.json。

【一键清理卸载】
- 在游戏根目录以 PowerShell 运行 .\\uninstall_wb14_test.ps1 可仅移除 WB14 测试文件（加 -RemovePrereqs 参数可连同 dinput8.dll 与 reframework-d2d.dll 一并移除）。
"""

UNINSTALL_PS1 = """param(
    [switch]$RemovePrereqs
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

$targets = @(
    "reframework\\autorun\\wb14_all_weapons_boost.lua",
    "reframework\\autorun\\wb14_wp03_long_sword.lua",
    "reframework\\autorun\\wb14_wp09_charge_blade.lua",
    "reframework\\autorun\\wb14_wp10_insect_glaive.lua",
    "reframework\\autorun\\wb14",
    "reframework\\images\\WB14",
    "reframework\\images\\WB14_HUD",
    "reframework\\images\\WB14_HUD_CB",
    "reframework\\images\\ls_radiance_slash_v2",
    "reframework\\images\\ls_radiance_flash_v110b",
    "reframework\\fonts\\LongSwordBoostUI-v15.ttf",
    "reframework\\fonts\\ChargeBladeBoostUI-v12.ttf",
    "natives\\stm\\wb_boost",
    "natives\\stm\\ls_boost",
    "natives\\stm\\cb_boost",
    "README-QUICKTEST.txt"
)
if ($RemovePrereqs) {
    $targets += @(
        "dinput8.dll",
        "reframework_revision.txt",
        "reframework\\plugins\\reframework-d2d.dll"
    )
}

foreach ($rel in $targets) {
    $full = Join-Path $root $rel
    if (Test-Path $full) {
        Remove-Item -LiteralPath $full -Recurse -Force
        Write-Host "Removed: $rel"
    }
}
Write-Host "WB14 cleanup finished."
"""


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def write_deterministic_zip(dest: Path, entries: dict[str, bytes]) -> dict:
    with zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for rel, blob in sorted(entries.items()):
            zi = zipfile.ZipInfo(rel, (2026, 12, 14, 0, 0, 0))
            z.writestr(zi, blob, compress_type=zipfile.ZIP_DEFLATED)

    with zipfile.ZipFile(dest, "r") as z:
        assert z.testzip() is None, f"Zip integrity check failed: {dest}"
        assert {n: z.read(n) for n in z.namelist()} == entries

    raw = dest.read_bytes()
    return {
        "name": dest.name,
        "path": str(dest),
        "bytes": len(raw),
        "sha256": sha256_bytes(raw),
        "files": len(entries),
    }


def package_release(tag: str | None = None) -> dict:
    tag = tag or f"v{VERSION}-test"
    assert REF_ZIP.is_file(), f"Missing prerequisite REFramework archive: {REF_ZIP}"
    assert D2D_DLL.is_file(), f"Missing REFramework-D2D plugin: {D2D_DLL}"

    # Ensure ALL standalone packages + All-Weapons bundle receive latest L0 updates
    manifest = build_target(None, True, True)
    all_zip = Path(manifest["all"]["zip"])
    assert all_zip.is_file()

    with zipfile.ZipFile(REF_ZIP, "r") as zf:
        dinput8_bytes = zf.read("dinput8.dll")
        rev_bytes = zf.read("reframework_revision.txt")

    actual_dinput8 = sha256_bytes(dinput8_bytes)
    assert actual_dinput8 == EXPECTED_DINPUT8_SHA256, (
        f"REFramework dinput8.dll SHA-256 mismatch: {actual_dinput8} != {EXPECTED_DINPUT8_SHA256}"
    )
    d2d_bytes = D2D_DLL.read_bytes()

    rel_dir = DIST_DIR / "release" / tag
    rel_dir.mkdir(parents=True, exist_ok=True)

    # 1. Prerequisites bundle
    prereq_entries = {
        "dinput8.dll": dinput8_bytes,
        "reframework_revision.txt": rev_bytes,
        "reframework/plugins/reframework-d2d.dll": d2d_bytes,
        "re2_fw_config.txt": RE2_FW_CONFIG_PRESET.encode("utf-8"),
        "README-PREREQ.txt": README_PREREQ.encode("utf-8"),
    }
    info_prereq = write_deterministic_zip(rel_dir / "00-Prerequisites-REFramework-D2D.zip", prereq_entries)

    # 2 & 3. Exact copies of ALL Fluffy standalone weapon packages + All-Weapons bundle
    standalone_infos = []
    for wk in sorted(WEAPON_REGISTRY.keys()):
        szip = Path(manifest[wk]["zip"])
        shutil.copy2(szip, rel_dir / szip.name)
        standalone_infos.append({
            "key": wk,
            "name": szip.name,
            "path": str(rel_dir / szip.name),
            "bytes": (rel_dir / szip.name).stat().st_size,
            "sha256": sha256_bytes((rel_dir / szip.name).read_bytes()),
            "purpose": f"Fluffy Mod Manager 独立分装包（{WEAPON_REGISTRY[wk]['mod_name']}）",
        })

    shutil.copy2(all_zip, rel_dir / all_zip.name)
    info_all = {
        "name": all_zip.name,
        "path": str(rel_dir / all_zip.name),
        "bytes": (rel_dir / all_zip.name).stat().st_size,
        "sha256": sha256_bytes((rel_dir / all_zip.name).read_bytes()),
    }

    # 4. One-click QuickTest bundle
    quick_entries = {
        "dinput8.dll": dinput8_bytes,
        "reframework_revision.txt": rev_bytes,
        "reframework/plugins/reframework-d2d.dll": d2d_bytes,
        "re2_fw_config.txt": RE2_FW_CONFIG_PRESET.encode("utf-8"),
        "README-QUICKTEST.txt": README_QUICKTEST.encode("utf-8"),
        "uninstall_wb14_test.ps1": UNINSTALL_PS1.encode("utf-8"),
    }
    with zipfile.ZipFile(all_zip, "r") as zall:
        for name in zall.namelist():
            if name == "modinfo.ini":
                continue
            quick_entries[name] = zall.read(name)

    info_quick = write_deterministic_zip(rel_dir / f"WB14-QuickTest-Bundle-v{VERSION}.zip", quick_entries)

    results = [info_prereq] + standalone_infos + [info_all, info_quick]

    # 5. SHA256SUMS.txt
    sums_txt = "".join(f"{r['sha256']}  {r['name']}\n" for r in results)
    (rel_dir / "SHA256SUMS.txt").write_text(sums_txt, encoding="utf-8")

    # 6. RELEASE_NOTES.md
    standalone_rows = "\n".join(
        f"| `{s['name']}` | {s['bytes']:,} B | `{s['sha256'][:16]}...` | {s['purpose']} |"
        for s in standalone_infos
    )
    notes = f"""# Wilds Bracer (WB14) {tag}

> **Private Test Build / 内测分发包** — 面向《怪物猎人：荒野》正式版（Retail）的 14 武器增幅护腕架构原型，当前实装 **`Wp10` 操虫棍 (Insect Glaive)** 与共有 L0 底座（独立分页设置 UI + 自动检测空闲唤起键 / 交互改键 / 手柄原生输入流 / 混合预输入引擎 / 平滑切招）。

## 本版重点更新 / Highlights (`{tag}`)
- **Beta 空格延迟判定（`core/dodge_delay.lua`）**：
  - 按下 `空格` 后先开启可调延迟窗口（默认 `60ms`，支持 `20–150ms`），期间若补按 `R` / 攻击键等可升级为**撑杆跳 / 特殊纳刀 / 对应组合招式**，超时无后续则按当时环境自然翻滚，防止晚按误翻滚或直接失招。
  - 生效范围支持选择：**操虫棍 & 太刀（Beta 默认）** / **全部武器** / **禁用**，已在独立 UI「按键」页可直接调节，并自动同步打包至所有独立分装包与全武器整合包。
- **继承 `v0.9.4` 独立分页式设置 UI 与自动空闲唤起键**：进游戏自动扫描 `app.GameInputManager` 挑出首个未占用热键打开多标签 UI。
- **继承 `v0.9.3` / `v0.9.2` 核心能力**：L0 `motion_player`（两阶段载体提交、`CrossFade + Smooth` 融合、`ActionRootTransRate` 保护、1 帧陈旧帧屏蔽）与混合原生 `checkCommand` + L0 双通道预输入。

## 分发文件清单 / Release Assets

| 文件 | 大小 | SHA-256 (前16位) | 用途 |
|---|---|---|---|
| `WB14-QuickTest-Bundle-v{VERSION}.zip` | {info_quick['bytes']:,} B | `{info_quick['sha256'][:16]}...` | **【新手测试推荐】一键整合包**：内含新版前置 + 全武器包，直接解压至游戏根目录即玩 |
| `00-Prerequisites-REFramework-D2D.zip` | {info_prereq['bytes']:,} B | `{info_prereq['sha256'][:16]}...` | **纯前置包**：REFramework (2026-11-04 `f00d6bee`) + REFramework-D2D + `LooseFileLoader_Enabled=true` 预设 |
{standalone_rows}
| `{info_all['name']}` | {info_all['bytes']:,} B | `{info_all['sha256'][:16]}...` | Fluffy Mod Manager 全武器整合包（含共有底座 + 当前已实装武器） |
| `SHA256SUMS.txt` | — | — | 以上 {len(results)} 个压缩包的完整 SHA-256 校验文件 |

> **重要前置提醒**：切勿使用 2025-12-14 或更早的 `dinput8.dll`，否则会出现加载大厅卡死或 `LooseFileLoader` 失效。本包内 `dinput8.dll` 为 2026-11-04 编译版（SHA-256: `{EXPECTED_DINPUT8_SHA256}`）。

## 安装方法 / How to Install

### 方式 A：直接测试（推荐）
1. 完全关闭游戏，下载 `WB14-QuickTest-Bundle-v{VERSION}.zip`。
2. 解压至游戏根目录（`MonsterHunterWilds.exe` 所在目录）。
3. 进入游戏后携带 **操虫棍** 前往训练场；按屏幕 HUD 旁提示的 **自动空闲唤起键**（或按 `Insert` 在 `Script Generated UI` 里点击按钮）即可打开 **WB14 独立多标签设置窗口**。

### 方式 B：使用 Fluffy Mod Manager
1. 先将 `00-Prerequisites-REFramework-D2D.zip` 解压到游戏根目录。
2. 将任一独立分装包或 `WB14-AllWeapons-Fluffy.zip` 拖入 Fluffy Mod Manager 启用即可。

## 默认键位（对齐 Beta 默认操作，支持独立 UI 内实时改键）

| 功能 | 键鼠默认 | 手柄默认 |
|---|---|---|
| 独立设置窗口唤起 / 关闭 | **自动检测首个未被游戏占用的空闲键**（默认优先 `F8/F7/F6/F9/...`，可自定义） | — |
| 原地开启 / 主动解除增幅 | `G`（可改键） | `L3 + R3`（双摇杆按下，可选 `LB + L3` / 禁用） |
| 发动增幅驱动技（Boosted Offset Spiral） | `G + 左键 + 右键` 或单键 `Z`（均可在独立 UI 修改/开关） | `RB + Y + B` / `R1 + △ + ○`（兼容 `L3 + R3 + Y + B`） |
| 螺旋斩后轻/重攻击派生 | 左键（虫斩连击）/ 右键（飞圆斩） | `Y` / `△`（虫斩连击）、`B` / `○`（飞圆斩） |
| 紧急动作复位 | `Backspace`（可改键） | — |

## 校验汇总 / Full Checksums
```
{sums_txt.strip()}
```
"""
    (rel_dir / "RELEASE_NOTES.md").write_text(notes, encoding="utf-8")
    return {"tag": tag, "dir": str(rel_dir), "assets": results}


if __name__ == "__main__":
    res = package_release()
    print(f"Release packaged at: {res['dir']}")
    for a in res["assets"]:
        print(f"  {a['name']}: {a['bytes']} B, sha256={a['sha256']}")
