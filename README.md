# Wilds Bracer (WB14)

**Monster Hunter Wilds (Retail)** All-14-Weapons Boost Bracer (`增幅护腕`) framework & weapon plugins — modeled on the battle-tested L0/L1/L2 carrier-riding architecture of `LongSwordBoost` / `ChargeBladeBoost` (`0` `SKIP_ORIGINAL`, native `checkCommandResult` / `checkCancelMotion` / `makeActualAttackParam` / `HitController` hooks, isolated `.motbank.4` + `DynamicMotionBank`).

> **Current Status (`v0.9.5-test`)**: Shared L0 Boost runtime, D2D HUD (with `[Key] UI` hint), independent tabbed ImGui Settings Window + automatic unused-key detection, Beta **Space / Dodge Chord Delay** (Insect Glaive & Long Sword default, configurable 20–150ms / All Weapons / Disabled), interactive key rebinding + JSON config persistence, hybrid native + action-token pre-input engine, L0 smooth motion player (`CrossFade + Smooth`, two-phase carrier commit, `ActionRootTransRate` guard, 1-frame stale-frame barrier, weapon constraint guard), and **`Wp10` Insect Glaive (操虫棍)** are implemented and verified offline across both standalone and all-in-one packages in Lua 5.1 and Lua 5.4. Pre-built test bundles (including working prerequisites) are published in **GitHub Releases**.
> **Roadmap**: `Wp03` Long Sword & `Wp09` Charge Blade (plus the remaining 11 weapons) will be natively implemented into `wb14` on top of this shared L0 pre-input & `checkCommandResult` platform.

---

## 快速安装测试 / Quick Test Installation

建议直接从右侧 **Releases** 下载构建好的压缩包测试：

### 方式一：一键测试整合包（推荐初次测试）
1. 确保游戏完全关闭（`MonsterHunterWilds.exe` 未运行）。
2. 从 Release 下载 **`WB14-QuickTest-Bundle-v0.9.5.zip`**，直接解压到游戏根目录（与 `MonsterHunterWilds.exe` 同级）。
   - 已包含兼容的 **REFramework (`dinput8.dll` 2026-11-04 / `f00d6bee`)**、**REFramework-D2D**、`LooseFileLoader_Enabled=true` 预设，以及 `WB14` 全武器整合包（当前激活 `Wp10` 操虫棍）。
   - 如果你已有自己配置好的 `re2_fw_config.txt` 并选择不覆盖它，请在进游戏后按 `Insert` 打开菜单，手动勾选 `LooseFileLoader -> Enable Loose File Loader`。
3. 进游戏装备 **操虫棍** 进入训练场或任务即可测试；需要卸载时可在游戏根目录运行 `uninstall_wb14_test.ps1`。

### 方式二：前置包 + Fluffy Mod Manager 分装包
1. 下载 **`00-Prerequisites-REFramework-D2D.zip`** 解压到游戏根目录。
2. 下载独立分装包 **`WB14-Wp10-InsectGlaive-Fluffy.zip`** 或整合包 **`WB14-AllWeapons-Fluffy.zip`**，拖入 Fluffy Mod Manager 启用。

> [!IMPORTANT]
> 请勿使用 `2025-12-14` 或更早版本的 `dinput8.dll`，否则会出现加载大厅卡死、`[REManagedObject] Found release function at 0` 或 `LooseFileLoader` / `create_userdata` 失效问题。

---

## 默认键位与独立设置窗口 / Controls & Standalone UI

默认键位对齐 Ascendance Beta 习惯，进游戏会自动扫描 `app.GameInputManager` 并选择一个**未被游戏与 WB14 占用的空闲快捷键**（默认从 `F8/F7/F6/F9/...` 挑选，并在 HUD 旁显示 `[热键] UI`），直接按下即可独立唤起 **多标签设置窗口**（也可在 `Insert -> Script Generated UI` 点击打开），支持实时改键、开关组合键、切换手柄预设与一键重新扫描（自动保存至 `wb14_<tag>_config.json`）：

| 功能 | 键鼠默认 | 手柄默认 |
|---|---|---|
| 原地开启 / 主动解除增幅 | `G`（可改键） | `L3 + R3`（可选 `LB + L3` / 禁用） |
| 增幅驱动技（`Wp10`: 增幅相杀螺旋斩） | `G + 左键 + 右键` 或单键 `Z`（可改键/独立开关） | `RB + Y + B` / `R1 + △ + ○`（兼容 `L3 + R3 + Y + B`） |
| 螺旋斩后派生 | 左键（虫斩连击）/ 右键（飞圆斩） | `Y`/`△`（虫斩连击）、`B`/`○`（飞圆斩） |
| 紧急动作复位 | `Backspace`（可改键） | — |

---

## 仓库结构 / Repository Layout

```text
wb14/
├── src/
│   ├── core/            # native helpers, hotkey rebinding, JSON config, motion_banks, player, command_result, input
│   ├── boost/           # shared 3-stock / 25s timer / Focus & Power Prolonger / tent & mount pause state machine
│   ├── combat/          # safe shallow-cloned makeActualAttackParam multiplier & Offset/Parry controller
│   ├── ui/              # ZH/EN locales, 75-sprite D2D HUD + fallback renderer, REFramework ImGui menu
│   ├── weapons/         # L2 weapon plugins (currently wp10_insect_glaive.lua)
│   └── lifecycle.lua    # runtime hook & tick wiring
├── tools/
│   ├── build_motbank.py # byte-exact mbnk v4 compiler
│   ├── package_release.py # packs 00-Prerequisites + Fluffy zips + QuickTest bundle + SHA256SUMS
│   └── trim_ref_mods.py # reference mod dead-asset trimmer
├── docs/architecture.md # 14-weapon L0/L1/L2 design & analysis notes
├── build.py             # dual-target Fluffy packager (--weapon wp10 / --all)
└── test_wb14.py         # Lua 5.1 & Lua 5.4 offline test suite
```

详见 [docs/architecture.md](docs/architecture.md)。

---

## 本地构建与测试 / Building & Testing Locally

需要 Python 3.10+ 与 `lupa`（支持 Lua 5.1 / 5.4 离线回归测试），并将武器二进制资产放置于本地未追踪的 `assets/`（以及 HUD 精灵图）：

```bash
# 构建单武器与全武器 Fluffy 包
python -B build.py

# 运行 Lua 5.1 与 Lua 5.4 全量离线回归测试
python -B test_wb14.py

# 打包前置、Fluffy 包与一键测试包（产出位于 dist/release/）
python -B tools/package_release.py
```

---

## 致谢与说明 / Credits & Notice

- [REFramework](https://github.com/praydog/REFramework) (`praydog`)
- [REFramework-D2D](https://github.com/cursey/reframework-d2d) (`cursey`)
- 本仓库当前为 **Private 测试分发仓库**，核心代码架构参考已公开的 `LongSwordBoost` / `ChargeBladeBoost` 工程范式重构；后续计划逐步补充其余 13 种武器插件与 L1 Cancel/CLIP 重编工具链。
