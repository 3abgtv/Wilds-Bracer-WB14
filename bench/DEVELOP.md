# 开发工具手册

在 main 派生的工作目录运行，使用已安装 `bench/requirements.txt` 的解释器。示例 `python` 可替换为虚拟环境 Python。不要用 `-O`。除安装依赖和获取公开基线外，工具离线运行，不会写入游戏目录。

## SDK 和插件

游戏模组版本与 SDK 分开。`build.py` 中 `SDK_VERSION` 当前为 **1.0.0**，运行时读取 `mod.SDK_VERSION`。每个 `WEAPON_REGISTRY` 项声明 `sdk_min`，生成器默认写当前版本。要求三段数字、同一主版本且本机不低于最低版本。破坏接口升级主版本，向后兼容新增接口升级次版本，兼容修复升级补丁版本。禁止为通过检查擅自调低最低版本。L0 公开接口、调用约定见 [CONTRACT](CONTRACT.md)。

```powershell
python -B bench/kit.py claims
python -B bench/kit.py audit
python -B bench/kit.py moves wp03
python -B bench/kit.py moves 一闪
```

## 资源分配

[资源表](../docs/registry/resources.csv)初始登记 v1.2.2-test 的 22 个动作库条目、8 个音库、117 个特效路径。基线的 0 号为共享资源，不分配给新插件。新增前先搜索表和 Issue，在同一 PR 中增加 `owner,kind,id,path`。使用小写路径，ID 为十进制。每个命名空间内唯一，不能据此断言与游戏或所有第三方 MOD 无冲突。

| kind | 登记方式 |
|---|---|
| motion | 从 motbank.4 读取各条 bank_id，同一文件可有多条 |
| sound | Wwise BKHD 音库内部 ID，非声音事件 ID |
| effect | 完整路径去掉 .efx.版本，以目录区分同名效果 |
| vfx_id | 已有证据的数字特效 ID，需单独登记。工具不解析 EFX 内部事件 |

新武器资源只放在 `assets/wpNN/natives/stm/wb_boost/wpNN/` 下，表中 path 从 natives 开始。打包时校验资源归属、路径、编号和扩展类型。原三把和共享资源按固定基线核对。新的贴图、模型等遵循专用路径；有外部依赖的插件须额外提交可复现的资源生成说明。CI 不拥有私有资源，若缺已登记文件会给出警告并跳过相应包。本地正常打包缺件会失败。

## DEMO 对照

[公开摘要](../docs/registry/moves.csv)包括 11 把近战武器的选定观察值与部分插件动作映射。动作值不等于最终伤害。数值参考流川神木的凌越 DEMO 手测与 [项目核对记录](../docs/DEMO_1.2.0.md)。未核实的帧、按键、库号和三把远程数据保持空缺。录入新观察时注明来源、版本和实测条件。维护者可在本地导入合法持有的中文汇总表：

```powershell
python -B bench/kit.py import-demo "路径/凌越DEMO动作改动_汇总.csv"
python -B bench/kit.py moves 逆袈裟 --local
```

输入列为武器、招式名、动作值、DEMO动作值。输出 `dist/bench/local-demo.csv`，仅保留对照字段和原行序号，控制台显示数量和源文件哈希。不提交原表。查不到时核对武器名或关键字。

## 独立 Fluffy 测试包

下载 [v1.2.2-test 全量包](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v1.2.2-test/WB14-AllWeapons-Fluffy.zip)到仓库外。不要重新压缩。工具校验 SHA-256，读取共享资源和目标武器资源，入口由当前目录源码重建，包含当前 SDK 和调试面板。

```powershell
$zip = "../WB14-AllWeapons-Fluffy.zip"
python -B bench/wb.py existing --release $zip
python -B bench/kit.py pack wp09 $zip
python -B bench/kit.py pack all $zip
```

`all` 逐个生成独立包。`dist/bench/` 下的 DEV ZIP 带内容哈希和同名校验文件。新插件即使没有专属素材也能测试 L0 开关，工具不会生成不存在的动作。太刀和盾斧默认套用 `refine_wpNN`。已在隔离环境重新生成两套引擎时，验证 `existing --generated` 再使用 `pack wp09 $zip --generated`，仍以公开包提供素材。原三把若改动素材本身，需[维护者整包流程](GUIDE.md)，普通独立打包不会读取私有素材替代基线。

退出游戏，备份配置，在 Fluffy 停用所有其他 WB14 包，一次只装一个 DEV 包。安装前置按[主线说明](https://github.com/OranImp/Wilds-Bracer-WB14/tree/main)。进入本地单人训练场测试。回滚时退出、停用 DEV、恢复原包和配置。测试包不得和统一包叠装。

## 开发者实时面板

使用本次源码构建的包。打开 WB14 独立设置窗口（默认 F9，冲突时看 REFramework 菜单中的实际按键），第一标签勾选“开发者实时面板”，再关闭设置窗口。该功能默认关闭，不写配置。显示武器、动作类和类别/索引、库号、动作号、当前帧、按住和近期输入、储备、剩余时间、命中回调次数、最近攻击动作值和 Lua tick 耗时。动作采样间隔约 50 ms，无法捕捉每个过渡帧。

`Probe damage fields` 只在点击时枚举当前运行时的怪物受伤数据字段，后续命中最多读十个名称含 damage 的数值字段。原始字段未确认含义时不作为最终伤害；没有可靠字段时显示无样本，实际伤害以训练场数字交叉核对。关闭面板或换武器会清除采样。不得依此修改游戏内存。
