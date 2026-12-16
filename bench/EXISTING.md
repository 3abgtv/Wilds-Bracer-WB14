# 优化现有武器

先按[开发者指南第一节](GUIDE.md)准备两个目录，把分支名改为例如 `fix/wp09-focus`。以下命令在 `wb14-dev` 根目录运行，沿用 `$py` 和 `$tool`。修改旧武器无需 `new`。

## 先选修改位置

| 症状 | 先查这里 | 可公开复现的检查 |
|---|---|---|
| 三把都扣错豆、暂停失效、切换重复扣费 | `src/boost/state.lua`、`src/core/player.lua`、`src/core/weapon_host.lua` | `existing` 和 `existing --release` |
| 键鼠、摇杆组合键、翻滚前摇 | `src/core/input.lua`、`dodge_delay.lua`、`tools/port_ref_weapons.py` 的手柄桥接 | `existing`，再测实机改键、专用键回退、手柄自定义组合、长按和菜单关闭边沿 |
| 操虫棍动作、打断、派生 | `src/weapons/wp10_insect_glaive.lua`、`src/core/motion_player.lua`、`test_wb14.py` 中的 `TESTS` | `existing wp10` |
| 太刀或盾斧专属动作逻辑 | `tools/port_ref_weapons.py`、`src/weapons/wp03_long_sword.lua` 或 `wp09_charge_blade.lua` | `adapt` 和 `existing --release` |
| 伤害、体力、卡肉 | `src/core/combat_rules.lua`、`src/combat/damage.lua`、武器插件 | 对照 [DEMO 数据](../docs/DEMO_1.2.0.md)，给出原始值、预期与误差 |
| HUD、镜头、声音 | `src/core/presentation.lua`、`src/ui/`、`src/core/boost_audio.lua` 及托管调用点 | 冷启动、互切、同一 serial 去重、离场释放，音画须实测 |

## 1. 不依赖资源的基线

```powershell
& $py -B $tool existing
& $py -B $tool existing wp10
& $py -B $tool existing wp03
& $py -B $tool existing wp09
```

第一行跑三把，其余用于定位。Lua 5.1 / 5.4 分别运行。操虫棍直接运行源码和现有用例；太刀与盾斧运行真实宿主、手柄桥接及模拟引擎。先写会失败的回归，再修改，最后跑三把。操虫棍回归可加在 `test_wb14.py` 的 `TESTS` 关停前，托管公共回归可加在 `HOSTED_TAIL`，注意恢复测试中修改的输入和配置。

## 2. 用公开包运行真实托管 Lua

从 [v1.2.2-test](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v1.2.2-test) 下载原样的 `WB14-AllWeapons-Fluffy.zip` 放在两个仓库外层。不必安装、解包或启动游戏。

```powershell
$zip = (Resolve-Path ../WB14-AllWeapons-Fluffy.zip).Path
& $py -B $tool existing --release $zip
```

工具校验固定 SHA-256 `39ae5c6499bdfbb690587a033cc3b86633c7cd614bf1b28e94a6c77e873ee806`，从包中读取两份引擎，在内存里配合**当前工作目录源码组装的 L0**，使用 Lua 5.4 运行 `tools/test_p0.py` 的三组初始武器与切换测试。`--release` 和 `--generated` 始终执行三组。游戏 SDK 仍为模拟。预发布包里的引擎版本固定，更换基线必须重新审阅并更新哈希。

## 3. 修改太刀或盾斧专属引擎

若只改共享层，跳过本节。直接编辑忽略目录下的生成文件会在下次生成时丢失。以下以盾斧为例，太刀用 `wp03`。

```powershell
& $py -B $tool adapt wp09
git diff -- tools/port_ref_weapons.py
& $py -B $tool existing --release $zip
```

首次执行 `adapt` 创建 `refine_wp09(source)` 和 `tests/wp09_host.lua`，让维护者在 `integrate_engine` 后写出引擎前调用同一个函数。空模板会触发 `refinement has no effect`，用于阻止提交空修改。目标分支已有入口时直接复用。不要把参考工程、整份引擎或压缩包提交进仓库。

**练习**　在临时功能分支将生成的函数体改为下例，确认一次唯一锚点替换能进入实际加载的模块。仅用于练习，正式 PR 删除探针并改成真实修复和行为断言。

```python
def refine_wp09(source: str) -> str:
    return replace_once(source, "mod.wb14=_G.WB14_HOST",
                        "mod.wb14=_G.WB14_HOST;mod.bench_probe=true",
                        "wp09 integration exercise")
```

在 `tests/wp09_host.lua` 末尾加入 `assert(engine.bench_probe == true)`，重跑 `existing --release $zip`。用例位于模拟猎人就绪后、共享 P0 断言前。真实改动应核对引擎里的唯一锚点，对缺失或重复直接报错，禁止全局字符串替换、硬编码内存地址或关闭校验。不能使用 Python `-O`。小改动尽量落在共享源码；跨多个模块的变化拆成可独立审查的函数。

**覆盖边界**　`--release` 只应用当前的 `refine_wp03` / `refine_wp09`，不会重放更早的移植步骤或重建动作、资源。直接修改 `integrate_engine`、原始资源转换或移植前逻辑时，需要维护者用合法本地输入在隔离副本重新生成。`tools/port_ref_weapons.py` 会清理和改写生成目录，先备份。重新生成后执行 `& $py -B $tool existing --generated`，此时直接使用本地两个引擎，避免二次套用。发布包里的脚本本来就已包含的改动也不得重复套用。完整验收还需[维护者整包流程](GUIDE.md)。

## 4. 提交前

在 PR 描述记录复现动作、按键顺序、原行为、预期、回归结果、版本及日志摘要。仅提交修复、必要生成步骤、测试与说明。托管改动的示例暂存清单为 `git add -- tools/port_ref_weapons.py tests/wp09_host.lua`。随后按[提交步骤](GUIDE.md)提交功能分支。没有实机证据的部分标注待验证。
