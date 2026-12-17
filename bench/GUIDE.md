# 从武器认领到 L0 观察插件 PR

## 1. 选对基线

查看 [武器登记](../docs/registry/weapons.csv) 和现有 Issue，先核对本地猎人的 `get_WeaponType()`。从上游最新 `main` 派生功能分支并向 `main` 提交草稿 PR。使用当前检出的工具，旧 bench 分支的生成器会走 SDK 1.x。

在自己的 Fork 中设置好 upstream 后执行以下示例。将 wp00 和 sample 替换为已核实的编号及英文短名。已有模块直接修改，勿再次生成。

```powershell
git status -sb
git fetch upstream main
git switch -c feat/wp00-sample upstream/main
git log -1 --oneline
python -B bench/wb.py demo
```

`demo` 在临时目录选择空闲编号，生成观察器并验证打包入口。若缺少 `src/native2/sdk.lua` 或看见生成器改动 `test_wb14.py`，请先检查分支和工具版本。

## 2. 生成观察器

```powershell
python -B bench/wb.py new wp00 sample
git status --short
python -B bench/wb.py check wp00
```

| 文件 | 职责 |
|---|---|
| `src/native2/weapons/wp00.json` | 声明 SDK、GUI025000 和自带护腕动画能力。 |
| `src/native2/weapons/wp00_sample.lua` | 实现 [观察回调](CONTRACT.md)，只处理传入的标量副本和本武器诊断表。 |
| `tests/wp00.lua` | 模拟键鼠、手柄及原生状态变化。补充武器特有的正反例、长按、打断和拒绝分支。 |
| `docs/wp00.md` | 记录证据、基线、限制、验收和回滚。 |

已有 alpha.1 观察器请将清单的 `sdk` 更新为 `2.0.0-alpha.2`，检查回调是否能在观察中断后重新初始化，再运行 `check wpNN`。可用 `sample.frame_index` 和 `sample.epoch` 判断连续性。`sample.serial` 为空时请放弃依赖本次激活序号的判定。

`new` 拒绝重名文件和已占用槽位。无须改动公共构建器或测试分派。已有 1.x 贡献请参阅[迁移表](CONTRACT.md#从-sdk-1x-迁移)，保留动作研究和实测记录。

已有插件直接运行 `python -B bench/wb.py check wp02` 等检查。以[双刀](../docs/wp02.md)为例，判断闪身需要前后两个有效动作样本和同一增幅序号。读取失败须丢弃配对，不能沿用旧帧或猜测缺失的库号。

## 3. 验证实际打包入口

```powershell
python -B bench/wb.py check wp00
python -B bench/kit.py audit
python -B tests/check_l0_alpha.py
python -B tests/check_cb07.py
python -B bench/selftest.py --l0
python -B build.py --l0
```

- `check` 解开临时生成的 L0 包，在 Lua 5.1 和 5.4 执行同一份 autorun 脚本，验证武器归属、接口版本、输入隔离、无额外结算、能力缺失、暂停、帐篷、切到操虫棍、切回和卸载。插件用例可用 `p.observation`、`ability`、`keyState`、`padState`、`tick(n,dt)`。只改模拟输入和能力，不能改真实储备。
- `audit` 检查所有清单和候选用例。只加入旧注册表、孤立模块、错误版本、旧 HUD 或旧 API 均应失败。CI 的负向测试会打印预期的 `PASS rejected`。
- 构建结果为 `dist/WB14-L0-2.0.0-alpha.2.zip`，只有 modinfo 和统一观察脚本，不需要旧包素材。勿使用旧独立武器构建命令验证新增插件。已有武器兼容测试见 [EXISTING](EXISTING.md)。

`check_cb07.py` 是现有盾斧的独立模拟，无需 HUD02 原包。新增二代观察器不能依赖盾斧引擎、兼容包或它的动作与特效回调。

## 4. 提交和验收

附上 [PR 清单](PR.md)，写明 SDK、来源和未覆盖项。运行 `git diff --check` 和 `git diff --cached --check`，核对提交只包含本次源码、清单、用例、接入文档及必要认领记录。不提交生成产物、游戏资源、第三方原件、密钥或本机目录。

实机验证需单独安排。完整 Ascendance 1.15 保留，禁止与其他 WB14 包叠装。只在授权的单人环境中验证，事前备份并演练恢复。模拟通过不能证明原生增幅激活、动作播放、界面可见或护腕表现。
