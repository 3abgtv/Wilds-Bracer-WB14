# WB14 bench · 武器开发工作台

[MIT License](LICENSE) · [适用范围](CONTRIBUTING.md#开源许可)

这里是给贡献者的开发分支。想安装模组请到 [main 的安装说明](https://github.com/OranImp/Wilds-Bracer-WB14/tree/main) 或 [预发布列表](https://github.com/OranImp/Wilds-Bracer-WB14/releases)。

**目标**　用仓库内的真实 L0 开发独立武器插件，提交可直接审查的 `main` PR。SDK 版本为 1.0.0，工具已同步进入 main，公开素材基线为 [v1.2.2-test · e9ca84f](https://github.com/OranImp/Wilds-Bracer-WB14/commit/e9ca84fc5d578e708deb8b2c690c622eb34e3d4f)。当前主线包含太刀 wp03、盾斧 wp09、操虫棍 wp10。新武器优先采用 wp10 的原生插件结构。

> 1.2.3 开发版统一由 L0 管理 Beta 原生 GUI025000，尚待实机验证。武器插件只提供增幅状态，不要单独绘制增幅条或添加贴图回退。测试时请检查 D2D 就绪前隐藏、面板创建重试和换武器后的显示。公开测试素材仍使用 v1.2.2-test。

| 入口 | 用途 |
|---|---|
| [优化现有武器](bench/EXISTING.md) | 跑三武器回归、用公开发行包验证真实托管 Lua、提交引擎修正 |
| [开发者指南](bench/GUIDE.md) | 两个目录、生成插件、本地测试、提 PR、排错 |
| [L0 接口与行为](bench/CONTRACT.md) | 生命周期、扣豆、输入、动作、命中、资源、性能 |
| [Agent 工作指令](AGENTS.md) | 可直接交给编码助手的任务流程与提示词 |
| [PR 模板](bench/PR.md) | 提交证据、风险和验收项 |
| [最小插件](bench/plugin.lua.in) · [测试](bench/case.lua.in) · [接入记录](bench/report.md.in) | `new` 自动生成，均可阅读修改 |
| [L0 源码](src/core) · [增幅状态机](src/boost/state.lua) · [操虫棍实例](src/weapons/wp10_insect_glaive.lua) | 直接来自主线，避免维护第二份底座 |

## 贡献者工具

[从 main 开始](CONTRIBUTING.md) · [调试、SDK 和独立测试包](bench/DEVELOP.md) · [认领表](docs/registry/weapons.csv) · [资源编号](docs/registry/resources.csv) · [DEMO 摘要](docs/registry/moves.csv) · [线上回归](https://github.com/OranImp/Wilds-Bracer-WB14/actions/workflows/wb14.yml)

## 先跑一个例子

在全新目录运行，推荐 Python 3.11 或 3.12，Git 和 PowerShell。只有克隆及安装依赖需要网络。若本机要求代理，请先按自己的网络环境配置 Git 和 pip。

```powershell
git clone --branch bench https://github.com/OranImp/Wilds-Bracer-WB14.git wb14-bench
cd wb14-bench
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r bench/requirements.txt
.\.venv\Scripts\python.exe -B bench/wb.py demo
.\.venv\Scripts\python.exe -B bench/selftest.py
```

看到 `PASS wp99 Lua 5.1` 和 `PASS wp99 Lua 5.4` 表示离线示例通过。`wp99` 只存在于模拟器中。自测还会在临时目录生成真实格式的插件，检查拒绝重复注册、非法编号和错误绑定。Linux / macOS 将 Python 路径替换为 `.venv/bin/python`。

**优化已有武器**　运行 `python -B bench/wb.py existing` 验证三把武器。持有 v1.2.2-test 全量包时，用 `python -B bench/wb.py existing --release <zip路径>` 加测太刀、盾斧的真实引擎脚本。请使用上面安装了 lupa 的解释器，详见[修改指南](bench/EXISTING.md)。

**新增武器**　按[开发者指南](bench/GUIDE.md)从最新 `main` 创建功能分支。工具留在旁边的 `wb14-bench`，不要把整个工作台合入主线。模拟测试不需要游戏、Steam、REFramework、私有资源或原作者工程。它无法保证引擎内动作、音画与操作手感，实机验证需单独记录。
