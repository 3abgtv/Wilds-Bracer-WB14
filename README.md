# WB14 1.1.4 测试版

[下载完整 Fluffy 统一安装包](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v1.1.4-test/WB14-AllWeapons-Fluffy.zip) · [版本说明与校验文件](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v1.1.4-test)

本版调整了 HUD 加载、护腕音效与特效、太刀镜头。拔刀二连斩整招基础耐力为 40。仅用于本地单人测试。

[太刀 DEMO 倍率与表现移植进度](docs/DEMO_1.1.1.md)。下方 1.1.0 报告的伤害对照为旧版记录。

太刀、盾斧、操虫棍已接入共享底座。本版已通过离线测试，仍待实机验收。详见 [改造边界、伤害核对与测试步骤](docs/WB14_UNIFICATION.md)。请勿混装原作者太刀、盾斧或多个 WB14 包。

## 默认键位与独立设置窗口 / Controls & Standalone UI

默认键位对齐 Ascendance Beta 习惯，进游戏会自动扫描 `app.GameInputManager` 并选择一个**未被游戏与 WB14 占用的空闲快捷键**（默认从 `F9 起，实际以 HUD 为准` 挑选，并在 HUD 旁显示 `[热键] UI`），直接按下即可独立唤起 **多标签设置窗口**（也可在 `Insert -> Script Generated UI` 点击打开），支持实时改键、开关组合键、切换手柄预设与一键重新扫描（自动保存至 `wb14_<tag>_config.json`）：

| 功能 | 键鼠默认 | 手柄默认 |
|---|---|---|
| 原地开启 / 主动解除增幅 | `G`（可改键） | `L3 + R3`（可选 `LB + L3` / 禁用） |
| 增幅驱动技（`Wp10`: 增幅相杀大车轮） | `G + 左键 + 右键` 或单键 `Z`（可改键/独立开关） | `RB + Y + B` / `R1 + △ + ○`（兼容 `L3 + R3 + Y + B`） |
| 大车轮后派生 | 左键（猎虫连斩）/ 右键（飞圆斩） | `Y`/`△`（猎虫连斩）、`B`/`○`（飞圆斩） |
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
│   ├── weapons/         # L2 weapon plugins (wp03, wp09, wp10)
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
- 本仓库当前为 **公开测试仓库**，核心代码架构参考已公开的 `LongSwordBoost` / `ChargeBladeBoost` 工程范式重构；后续计划逐步补充其余 11 种武器插件与 L1 Cancel/CLIP 重编工具链。
