# 从空目录到可审查的武器 PR

## 1. 区分工作台和贡献目录

优先使用[主线单目录流程](../CONTRIBUTING.md)，工具变量可改为 $tool = "bench/wb.py"。如需单独维护工具，以下为双目录流程，先完成 [bench 快速开始](https://github.com/OranImp/Wilds-Bracer-WB14/tree/bench)。在 GitHub 将主仓库 Fork 至自己的账号。以下例子在 `wb14-bench` 中开始，两个目录并排放置。把账号改成自己的值。只在自己的功能分支提交。

```powershell
cd ..
$account = "你的GitHub账号"
git clone "https://github.com/$account/Wilds-Bracer-WB14.git" wb14-dev
cd wb14-dev
git remote add upstream https://github.com/OranImp/Wilds-Bracer-WB14.git
git fetch upstream main
git switch -c feat/wp00-sample upstream/main
$py = (Resolve-Path ../wb14-bench/.venv/Scripts/python.exe).Path
$tool = (Resolve-Path ../wb14-bench/bench/wb.py).Path
git status -sb
git rev-parse HEAD
git -C ../wb14-bench rev-parse HEAD
& $py -B $tool demo
```

`wp00 sample` 仅演示生成命令，不表示该编号对应你要开发的武器。先核对游戏中本地猎人的 `get_WeaponType()`、[读取位置](../src/core/player.lua)和目标分支 `build.py` 的 `WEAPON_REGISTRY`。记录来源。若已有模块，直接在其功能分支修改，不运行 `new`。已有武器请转到[优化现有武器](EXISTING.md)。避免覆盖他人正在开发的槽位。

## 2. 生成和检查

在 `wb14-dev` 仓库根目录执行。下文所有 `wp00` 和 `sample` 需一起替换，编号两位、短名小写英文开头，只用字母、数字、下划线。

```powershell
& $py -B $tool new wp00 sample
git diff -- build.py
git status --short
& $py -B $tool check wp00
```

| 路径 | 需要做的事 |
|---|---|
| `build.py` | 已插入注册项，核对独立包名、入口、资源目录。统一包自动遍历注册表。 |
| `test_wb14.py` | 首次生成时加入独立测试分派，避免把新武器误当作 wp10。已有相同分派则不重复插入。 |
| `src/weapons/wp00_sample.lua` | 已实现 L0 手动增幅与清理。按[接口约定](CONTRACT.md)逐个加入有证据的动作和派生。 |
| `tests/wp00.lua` | 已测试 G、双摇杆、长按和不足一豆。添加候选武器的成功、拒绝、取消、动作未进入、切换回归。 |
| `docs/wp00.md` | 填写来源、键位、资源清单、验收和回滚。未知项保留待验证。 |

`new` 只运行一次，会拒绝已注册 ID、现有文件及在工作台直接生成。`check` 可重复执行。模板能开增幅，没有实际新招。若引入延迟启动，请在测试里模拟载体动作进入和推进帧，再断言扣费。切勿用直接写状态替代输入测试。

## 3. 测试覆盖和边界

- `demo` 在内存中把示例插入当前目录的真实 L0 与 wp10，使用 `test_wb14.py` 中的模拟输入、时间和 SDK。`selftest.py` 在临时目录验证生成器，输出 `PASS rejected` 表示按预期拒绝。
- `check` 在 Lua 5.1 和 5.4 编译单武器和统一入口，先单独运行候选用例，再实际执行候选插件与 wp10 的模拟切换、交接和关停。它不会调用游戏、写入游戏目录或加载托管引擎。它会执行工作目录中的 Python 和 Lua，先审阅陌生 PR，在隔离环境测试。
- 若要补模拟接口，先证明正式版存在该接口。保持 `test_wb14.py` 的 `MOCK_HEADER`、`TESTS` 和引导标记，新增用例写入 `tests/wpNN.lua`。模拟器的局部变量包括 `keyState`、`padState`、`curBankId`、`curMotId`、`motionFrame`、`curActionShort`，`tick(n,dt)` 按秒推进。`check.lua` 在用例后负责切换与退出，勿提前关停。
- 实机验收限本地单人。逐项记录键鼠及手柄冷启动、切入切出、当前豆重开、空储备、暂停与帐篷、受击/翻滚取消、挥空/命中、音画时序、连续十次操作的卡顿及退出恢复。没有资源时以 Draft PR 交接，不猜测结果。

## 4. 资源与维护者打包

开发者可以直接[用固定公开包生成独立测试包](DEVELOP.md)。下面是完整维护流程。

干净克隆不含 `assets/` 和 `src/weapons/engines/`。`build.py` 的发布模式依赖共享 HUD、字体、原生资源，托管武器还依赖生成引擎。维护者测试套件还需要仓库外的 `phase2/all_weapons` 等本地工具。没有这些材料时使用上面的离线检查，不删除校验、不造空文件。

在获授权的本地构建环境中，放到 `assets/wp00/` 的文件会按相对路径进入包根，例如 `assets/wp00/natives/stm/wb_boost/wp00/`。必须校验与共享包、其他武器的路径冲突。必要时提供独立、可复现的生成脚本与输入哈希。禁止提交游戏文件、未授权第三方代码、存档、令牌、个人路径或本机配置。

```powershell
python -B build.py --weapon wp00
python -B build.py --all
python -B test_wb14.py
python -B tools/test_p0.py
python -B tools/test_isolation.py
python -B tools/test_hosted_presentation.py
```

检查 `dist/` 的独立包及统一包，确认 `modinfo.ini`、唯一入口、资源和哈希。测试前退出游戏，备份现有 MOD 配置，Fluffy 停用旧包再单独启用测试包。回滚时停用测试包、恢复旧版本与备份配置。不得覆盖原始 PAK、EXE 或存档。发布由维护者另行执行。

## 5. 提交到 main

```powershell
git fetch upstream main
git diff --stat upstream/main...HEAD
& $py -B $tool check wp00
git add -- build.py test_wb14.py src/weapons/wp00_sample.lua tests/wp00.lua docs/wp00.md
git diff --cached --check
git diff --cached
git commit -m "Add wp00 sample through WB14 L0"
git diff --stat upstream/main...HEAD
git push -u origin feat/wp00-sample
```

在 GitHub 创建 PR，目标 `OranImp/Wilds-Bracer-WB14:main`，来源是自己 Fork 的功能分支。复制 [PR 模板](PR.md)。涉及 L0 通用能力时拆成可独立审查的提交，交代已有三把武器的影响。遇到注册表冲突保留其他武器项，再跑检查。未验收的功能注明 Draft。不要从 `bench` 直接提合并请求。

## 常见问题

| 现象 | 处理 |
|---|---|
| 找不到 lupa 或 lua51 | 使用同一虚拟环境的 Python 安装 `bench/requirements.txt`，避免混用系统解释器。 |
| Run from WB14 root | 保持当前目录为目标仓库根，工具路径指向旁边的 bench。新终端需重新设置 `$py` 和 `$tool`。 |
| Mock layout changed | 对照两个 SHA 检查主线是否修改了模拟头或引导标记。先更新工作台，不跳过检查。 |
| plugin missing / wrong owner | 对齐注册表、文件名、`id` 和数值 `wp_type`。检查启动错误和重复注册。 |
| 缺少 PNG、motbank 或 test_all_weapons | 进入了维护者整包流程。回到 `check`，在 PR 列出尚缺材料。 |
| 要撤销生成 | 先看 `git status` 和 `git diff`，只撤销新增注册块、首次加入的测试分派及自己确认未再编辑的三个文件。不要重置整个工作区。 |
