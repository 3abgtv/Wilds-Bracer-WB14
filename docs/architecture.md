# 荒野全 14 武器「增幅护腕」Mod 总体检查与底层架构蓝图

> 历史资料，保留当时的验证范围。当前开发和验收请参阅 [L0 玩家版](L0_PLAYER.md)、[L0 观察 SDK](L0_ALPHA.md) 与 [盾斧兼容候选](CB07.md)。

> **更新日期**：2026-12-14  
> **基准参考**：`LongSwordBoost v2.0.9`（[mhwilds_long_sword_boost.lua](file:///E:/SteamLibrary/steamapps/common/MonsterHunterWilds/reframework/autorun/mhwilds_long_sword_boost.lua)，17,319 行 / 86 模块）+ 只读资料库 `MHWA Material` + 已转换的 14 武器 Beta 动作表（[all_weapons_catalog.tsv](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/all_weapons_catalog.tsv)，626 槽）。

---

## 一、总体检查与清理审计

### 1. 运行环境检查（正式版 `MonsterHunterWilds`）

| 检查项 | 当前状态 | 详情与核验依据 |
|---|---|---|
| 游戏进程 | 已确认操作时未运行 | 上一轮替换 REFramework 与安装均在无进程占用下完成；`re2_framework_log.txt` 仍留存 `14:31–14:34` 旧版 DLL 的日志（待下次启动游戏覆写） |
| REFramework (`dinput8.dll`) | **已升级至 `2026-11-04` 版** | Revision `f00d6bee503125180621a6666779499f9a30881d`，`23,096,320 B`（SHA-256 `748d6543...e5f`）；原 `2025-12-14` 旧版已备份至 [dinput8.dll.bak-2025-12-14](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/dinput8.dll.bak-2025-12-14) |
| LooseFileLoader | **已启用** | `re2_fw_config.txt` 中 `LooseFileLoader_Enabled=true` |
| `LongSwordBoost v2.0.9` + `D2D v1.4.1` | **已完整安装并校验** | 共安装 `2,166` 个文件（`2` 个 D2D + `2,164` 个有效文件，已跳过 `39` 个未引用旧版 `ls_radiance_v23..v37` 冗余文件）；可逆清单：[lsb_209_installed.json](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/wp03_lab/lsb_209_installed.json)，卸载脚本：[stage_lsb209.py](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/wp03_lab/stage_lsb209.py) |
| `MHWA Material` 只读资料库 | **完好无改动** | `python -B tools/query.py selftest` → **`10/10` PASS** |

> [!IMPORTANT]
> 请用已更新的 `2026-11-04` REFramework 启动一次游戏后，核对 [re2_framework_log.txt](file:///E:/SteamLibrary/steamapps/common/MonsterHunterWilds/re2_framework_log.txt) 头部提交哈希为 `f00d6bee`，并确认不再出现旧版的 `[REManagedObject] Found release function at 0`、`LooseFileLoader Failed` 与 `create_userdata Failed` 报错。

### 2. 工作区清理统计（`D:\工程\Wild Mods\增幅护腕\`）

- **清理前**：`261.64 MB`（`830` 个文件）
- **已删除**：`161.04 MB`（`610` 个过期中间文件、`27` 个实验子目录）
  - 清除 `phase2/local/` 中全部历史实验包（`WB03~WB08`、各类旧 `Preview` 压缩包、`*.offline-only.bin`、`geometry056/`、`obs2331/` 等）
  - 清除 `phase2/all_weapons/wp03_lab/` 中已由 `LongSwordBoost v2.0.9` 替代的 `events03/`、`live02/`、`perf031/`、`preview04~0514/`、`player060~080/` 及旧实验脚本
  - 清除 `phase2/` 下过期原型 目录（`pose_sync/`、`standalone/`、`runtime_26623353/`、`probe/`、`__pycache__/`）与 `分析记录/` 下的 `*.err`、`errors.log`、`__pycache__/`
- **清理后**：**`100.59 MB`（`220` 个核心保留文件）**

### 3. 核心保留资产清单

| 路径 | 用途与后续价值 |
|---|---|
| [stage_lsb209.py](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/wp03_lab/stage_lsb209.py) / [lsb_209_installed.json](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/wp03_lab/lsb_209_installed.json) | 唯一可逆卸载/重装当前 `LongSwordBoost v2.0.9` + `D2D` 的凭证 |
| [phase2/local/all_weapons/](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/all_weapons) | 已转换好的全部 14 种武器 Beta 动作包 `wbex00.motlist.992` – `wbex13.motlist.992` |
| [phase2/local/ui025000/](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/ui025000) | 提取自 Beta 的 HUD 精灵图资源（75 张） |
| [wp03_00.motlist.1296](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/wp03_00.motlist.1296) / [wp03_00.motlist.992](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/wp03_00.motlist.992) / [wpex03_00.motlist.1296](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/wpex03_00.motlist.1296) / [wbex03full.motlist.992](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/wbex03full.motlist.992) / [wbgauntlet.motlist.992](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/wbgauntlet.motlist.992) | CLIP 轨道与 `.motbank` / 护腕动作结构对照样本 |
| [all_weapons_catalog.tsv](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/all_weapons_catalog.tsv) / [build_all_weapons.py](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/build_all_weapons.py) / [test_all_weapons.py](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/all_weapons/test_all_weapons.py) | 14 武器 626 个动作槽的静态目录与离线测试框架 |
| [phase2/offline_proto/](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/offline_proto) / [第一阶段可行性报告.md](file:///D:/工程/Wild%20Mods/增幅护腕/第一阶段可行性报告.md) / `分析记录/` | `retail_wp03_api.json`、动作语义映射表、类型/依赖/证据 TSV |

---

## 二、`LongSwordBoost v2.0.9` 核心架构深度解析

它之所以能达到高完整度并拥有原生手感，关键在于**全程不跳过游戏主动作控制器（0 次 `SKIP_ORIGINAL`）**，而是通过 **83 处精准 `sdk.hook`** + **完整重编二进制资产** 深度嵌入引擎流水线：

```mermaid
flowchart TD
    Boot["bootstrap (UpdateBehavior 等待主角稳定 1.5s / 10 samples)"] --> Init["initialize_runtime (按需延迟装配 86 模块)"]
    Init --> Player["core/player (单主控快照 + WeaponType==3 门控)"]
    Player --> Input["core/command_result & core/input (Hook PlayerUtil::checkCommandResult)"]
    Input --> Banks["core/motion_banks (路径家族隔离挂载 6 套 .motbank.4)"]
    Input --> Actions["actions/* (借壳原生 cKijinCharge / cWalkBlend4 / cIaiWpOff / cUSlash)"]
    Banks --> Mot["natives: 重建 CLIP(Wp03Cancel) + _tree.motlist + .sbnk + .efx"]
    Actions --> Combat["combat/* (makeActualAttackParam 克隆改值 / HitController 相杀 / useStamina)"]
    Combat --> FX["fx/* (Terrain 防穿模运镜 / D2D 贴图 HUD / 定制光效与音效)"]
```

### 1. 五大核心工程机制拆解

1. **延迟自举与按武器动态挂载（`bootstrap` + `core/player` + `core/command_result`）**
   - 标题界面或切图时仅注册轻量级 `re.on_pre_application_entry("UpdateBehavior")` 采样器，等待 `app.PlayerManager:getMasterPlayer()` 且 `get_IsMaster()` + `get_IsUserControl()` + `BaseActionController:get_CurrentAction()` 连续稳定 `1.5` 秒（≥10 次采样）后再执行 `initialize_runtime()`。
   - 针对高频静态函数（如 `app.PlayerUtil::checkCommandResult`），**在未装备目标武器时不注册 Hook**；换武器或进出帐篷（`enterTent`/`exitTent`）自动校验 `WeaponHandling` 指针，防止跨武器或换区状态残留。

2. **原生命令流拦截与取消门控（零外部按键轮询）**
   - 直接 Hook **`app.PlayerUtil::checkCommandResult(cPlayerBTableCommandWork, BTABLE_COMMAND_OPTION, PlayerCommand.TYPE)`** 与 **`app.cPlayerCommandController::checkCancelMotion(Int32)`**。
   - **天然收益**：直接继承玩家在游戏内修改的键鼠/手柄按键映射、手柄斜向摇杆输入、组合键宽容窗口与官方 BTable 预输入判定，且通过 `checkHunterContinueFlag(DISABLE_PRESS)` 自动过滤过场/UI 封锁状态。
   - 手动检测类输入仅作为无法被原版 BTable 表达的补充入口（如独立单键增幅 `G`、光辉单键 `Z`）。

3. **「借壳原生载体」+ 路径家族 Bank 隔离（`core/motion_banks` + `actions/radiance_motion`）**
   - **借壳机制**：光辉移动（`ID 18`/`19`）与一闪直接借壳正式版 `cKijinCharge` / `WpCommonActions.cWalkBlend4` / 斩击载体运行；引擎继续原生负责地形碰撞、高度贴合、受击中断、霸体（`SUPER_ARMOR` / `HYPER_ARMOR`）、真实耗耐（`cHunterStamina::requestUseStaminaContinuous` / `update`）。
   - **防原版动作抢占**：在 `.motbank.4` 中同时挂载自研混合树 **`ls_radiance_v45_tree.motlist.992`**（含 `Player_UserVariable.uvar` / `CharacterCommonVariables.uvar`），防止 `cWalkBlend4::setMotion` 把动作切回原版普通走路/蓄力。
   - **按路径家族管理动态槽位**：不硬编码数字 `BankID` 判所有权，而是遍历 `getDynamicMotionBank` 读取 `get_MotionBank():get_ResourcePath()`，按资源路径正则识别自己挂载的槽位，支持热重载回收，且只在自身位于最末尾时弹出。
   - **根除刀与刀鞘错位**：在 `actions/sheathe_motion` / `radiance_motion` Hook **`app.Weapon::doWeaponVisualTrack`**、**`Weapon::constraint(Boolean)`** 与 **`Weapon::forceStopHandToOffInterpolation`**，消除跨 Bank 切招时的拔刀插值错位。

4. **真实战斗伤害、相杀与卡肉闭环（`combat/damage` + `combat/radiance_offset`）**
   - **伤害/属性改写（防污染原表）**：Hook `HunterCharacter::makeActualAttackParam(HitInfo, Boolean)`，当且仅当命中的攻击来自当前激活的招式上下文时，浅克隆 `cAttackParamPl` 修改物理动作值/倍率并记录 `d.copies[copyAddr] = source`，在动作结束/下次校验时还原 `source`，彻底避免污染原版招式参数；在 `evHit_AttackPostProcess` 与 `cHunterAttackPower::checkCondAttackHit` 中实现增幅状态异常必积累、部位/伤口/眩晕加成、斩味消耗与 `KATANA_00`/`KATANA_01` 原生卡肉类型。
   - **通用相杀（Offset）**：联合 Hook `HitController::notifyHitProc` / `refreshHitID`、`EnemyCharacter::evDamage` 与 `cHunterWp03Handling::doOnHit_AttackPost`，写入 `CollisionFilter.LAYER.ATTACK_PARRY_GET`、`HunterDef.PARRY_STATE.SUCCESS/HIT` 与 `EnemyDef.Damage.ACTION_TYPE.PARRY`，由引擎结算怪物大硬直与自动派生追击。

5. **离线资产精修（补齐动作之外的“视听与手感骨架”）**
   - **CLIP 重建**：保留并重编 `Wp03Cancel` 与 `PHASE` / `EFFECT` / `SOUND` 触发点（`clips = 3..5`），不再靠 Lua 帧数硬猜。
   - **倒地/受击起手无缝对齐**：为俯卧起身（`EX050`，动作 `161..164`）和仰卧起身（`EX052`，动作 `165..168`）建立正式版帧→增强纳刀进入帧查找表，做到起身丝滑快纳。
   - **防穿模运镜与多节点视觉系统**：相机追尾使用 `CollisionFilter.LAYER.TERRAIN` 射线防穿墙；特效通过 `EPVDataBase.EffectRelationType`（`FollowParent`/`World`/`FollowCamera`）绑定；音效单独打包 `ls_*.user.3` + `.sbnk.1.x64`。

---

## 三、面向全部 14 种武器（`Wp00`–`Wp13`）的统一底层架构蓝图

直接复制 14 份上万行单武器脚本无法维护。应当将 `LongSwordBoost` 验证成功的模式抽象为 **L0 共享引擎底座 + L1 离线资产编译器 + L2 武器插件** 三层架构：

```mermaid
flowchart LR
    subgraph L1["L1 离线资产管线 (Python 构建期)"]
        Raw["Beta wbex00..13.motlist.992 (已有 14 套 / 626 槽)"] --> Clip["CLIP & Cancel 重编器"]
        Clip --> Bank["自动生成 .motbank.4 + *_tree.motlist"]
        RawFx["Beta / Retail VFX & SFX 映射"] --> AvPack["生成 weapon_*.user.3 / .sbnk / .efx"]
    end

    subgraph L0["L0 共享核心底座 (常驻单一脚本)"]
        Boot["core/bootstrap (主控稳定采样)"] --> Reg["core/weapon_registry (监听 WeaponType 热切换)"]
        Reg --> Cmd["core/command_result (按武器过滤 BTable/Cancel Hook)"]
        Reg --> BankMgr["core/motion_bank_pool (路径命名空间动态 Bank 池)"]
        Boost["boost/* (通用 3 格储备 / 25s 计时 / 伤口回能 / 帐篷角力暂停)"] --> Combat["combat/* (Param克隆改值 / 通用相杀 / 耐力接口)"]
        Boost --> UI["ui/* (通用 Boost HUD 骨架 + D2D / 字体)"]
    end

    subgraph L2["L2 14 武器插件 (weapons/wp00..wp13.lua)"]
        W00["Wp00 大剑 / Wp04 大锤 (蓄力与相杀特化)"]
        W03["Wp03 太刀 (光辉 / 无双 / 强化纳刀)"]
        W08["Wp08 斩斧 / Wp09 盾斧 (形态槽 / 瓶联动)"]
        W11["Wp11 弓 / Wp12 重弩 / Wp13 轻弩 (弹壳 / 装填 / 蓄力)"]
    end

    Bank --> BankMgr
    AvPack --> Combat
    L2 <--> Reg
    L2 <--> Cmd
    L2 <--> Combat
```

### 1. L0 共享核心底座设计（14 武器复用率约 70%–80%）

| 模块 | 从太刀模组抽象出的通用契约 | 多武器关键改造点 |
|---|---|---|
| `core/weapon_registry` | 维护 `plugins[wpType]` 注册表与当前 `activePlugin` | **解除 `WeaponType==3` 硬编码**：监听 `get_WeaponType()` 与 `get_WeaponHandling()` 变化（支持主副武器快速切换！），切换瞬间调用旧插件 `teardown()`、卸载旧动态 Bank，再 `activate()` 新武器插件 |
| `core/motion_bank_pool` | 按 `wb_boost/wpXX/...motbank` 路径家族自动挂载与释放槽位 | **扩展动态槽位分配规则**：每把武器只保留 1–2 个活跃 `motbank`，仅在当前装备对应武器时挂载，切副武器即清理，避免超过 `64` 动态 Bank 上限 |
| `core/command_result` | 统一的 `checkCommandResult` + `checkCancelMotion` 事件总线 | 按 `activePlugin.interestedCommands` 路由；无插件注册的武器直接短路放行，零性能损耗 |
| `boost/state_machine` | 全武器通用的护腕增幅池（3 格 × 100、25s 基础时间、通用 +5% / 异常必积 / +20% 眩晕部位伤口、集中/强化持续、骑乘角力暂停） | 保持单一全局增幅储备还是分武器独立计费，通过配置统一管理；增幅触发时通过插件回调 `onBoostStart()` / `onBoostEnd()` 修改各武器专属强化态 |
| `combat/damage_pipeline` | `makeActualAttackParam` 浅克隆改写栈 + 还原表 + `evHit_AttackPostProcess` | 插件只需返回 `{mvScale, fixedDmg, ignoreSharpness, statusForce}` 修饰器；近战用 `cAttackParamPl`，远程自动兼容弹壳 `ShellBase` 伤害包 |
| `combat/offset_engine` | 通用 `HitController` + `ATTACK_PARRY_GET` + `PARRY_STATE.SUCCESS` 相杀判定器 | 通过插件声明 `isOffsetWindow(action, frame)` 即可复用给 `Wp00` 大剑（49槽/1相杀）、`Wp04` 大锤、`Wp08` 斩斧、`Wp05` 狩猎笛（2相杀）、`Wp06` 长枪（1相杀） |
| `ui/hud_framework` | D2D 贴图管理 + 文本字体 + 通用 `BOOST` 3 格储备与倒计时条 | 保留共用的左下/中下 `Boost` 储备主槽位，各武器专属提示（如光辉充能、盾斧瓶）作为独立小挂件由 `activePlugin.drawHud()` 绘制 |

### 2. L1 离线资产管线现状与缺口

目前已拥有全 14 种武器共 **626 个已转换基础槽位**（[wbex00..wbex13.motlist.992](file:///D:/工程/Wild%20Mods/增幅护腕/phase2/local/all_weapons)）：

| 武器 ID | 武器名 | 已转换槽数 | 含 `GAUNTLET_BOOST` 标记 | `PARRY` 标记 | 循环槽 `_Loop` |
|---|---|--:|--:|--:|--:|
| `Wp00` | 大剑 Great Sword | 49 | 23 | 1 | 5 |
| `Wp01` | 片手剑 Sword & Shield | 37 | 19 | 0 | 7 |
| `Wp02` | 双剑 Dual Blades | 53 | 5 | 0 | 2 |
| `Wp03` | 太刀 Long Sword | 43 | 18 | 4 | 9 |
| `Wp04` | 大锤 Hammer | 28 | 13 | 0 | 2 |
| `Wp05` | 狩猎笛 Hunting Horn | 21 | 11 | 2 | 1 |
| `Wp06` | 长枪 Lance | 52 | 21 | 1 | 9 |
| `Wp07` | 铳枪 Gunlance | 56 | 15 | 0 | 12 |
| `Wp08` | 斩击斧 Switch Axe | 46 | 13 | 0 | 1 |
| `Wp09` | 盾斧 Charge Blade | 55 | 16 | 0 | 3 |
| `Wp10` | 操虫棍 Insect Glaive | 43 | 20 | 0 | 2 |
| `Wp11` | 弓 Bow | 29 | 8 | 0 | 1 |
| `Wp12` | 重弩 Heavy Bowgun | 44 | 13 | 0 | 3 |
| `Wp13` | 轻弩 Light Bowgun | 70 | 49 | 0 | 21 |

要让这 14 套资产从“裸骨架”变成“可直接借壳跑在引擎上”，下一步只需补齐 **3 个共享 Python 离线构建器**：
1. **CLIP & Cancel 轨道保留/重编器**（对比 `wpex03_00.motlist.1296` 与 `ls_radiance_v45.motlist.992`）：不再粗暴把 `clip_count` 设为 0，而是将 Beta `PHASE_n` / `WEAPON` / `PARRY` 节点转换为正式版可识别的 `WpXXCancel` / 特效触发关键帧。
2. **`.motbank.4` + `*_tree.motlist.992` 自动生成器**：参考 [ls_radiance_v45.motbank.4](file:///E:/SteamLibrary/steamapps/common/MonsterHunterWilds/natives/stm/ls_boost/motion/ls_radiance_v45.motbank.4)（仅 394 B），自动为带 `_Loop` 移动槽的武器（尤其 `Wp00`/`Wp03`/`Wp06`/`Wp07`/`Wp13`）生成防原版动作抢占的混合树 `*_tree.motlist.992`。
3. **`weapon_*.user.3` 挂音效 + `.efx` 索引清单**：为各武器声明式绑定专属增幅点火/释放音效与特效表，共享底层 `flame`/`sparks` 模块。

### 3. L2 武器插件契约与 14 武器分批落地路线

每个武器插件只需实现以下标准接口，即可接入 L0 底座：

```lua
-- weapons/wpXX_template.lua 标准契约
return {
    wpType = 0, -- app.WeaponDef.TYPE
    banks = { { family = "main", path = "wb_boost/wp00/wb00_boost.motbank", uvar = true } },
    carrierHooks = function(ctx) end,      -- 只注册当前武器的 cWpXXAction.* doEnter/doUpdate Hook
    interestedCommands = { ... },          -- 需要拦截的 PlayerCommand.TYPE 掩码
    onCommand = function(ticket, cmd, opt, nativeRet) end,
    getDamageMod = function(action, attackParam, hitInfo) end,
    isOffsetWindow = function(action, frame) end,
    onWeaponConstraint = function(weapon, receiver) end, -- 解决武器部件与骨骼约束错位
    onTeardown = function() end,           -- 切武器/卸下时清理所有动作状态与特效
}
```

**推荐分 4 批落地顺序**：
- **Phase 0（底座抽离 + 兼容验证）**：抽离 L0 核心底座，首先把已有 `Wp03` 太刀规则与 `wp03_00` CLIP 对照验证跑通（或与现有 `LongSwordBoost` 路线对齐）。
- **Phase 1（同构近战：蓄力/相杀类 — `Wp00` 大剑、`Wp04` 大锤、`Wp08` 斩斧、`Wp09` 盾斧）**：重点复用 `combat/offset_engine` 与蓄力载体接管，`Wp00`（49 槽）与 `Wp09`（55 槽）素材与机制最丰富。
- **Phase 2（高频连段/盾防/空战近战 — `Wp01` 片手、`Wp02` 双剑、`Wp05` 狩猎笛、`Wp06` 长枪、`Wp07` 铳枪、`Wp10` 操虫棍）**：其中 `Wp06`/`Wp07`（各 9/12 个 `_Loop` 槽）复用 `cWalkBlend4` + `*_tree` 跑动/防反模板；`Wp07` 炮击与 `Wp10` 猎虫需额外挂接 `createShell` 与虫子动作同步。
- **Phase 3（远程三武器 — `Wp11` 弓、`Wp12` 重弩、`Wp13` 轻弩）**：`Wp13` 轻弩高达 70 槽 / 21 个循环槽（包含大量射击/装填/垫步变体），需为 L0 的 `damage_pipeline` 增加远程弹丸（`app.cShellBase`）与耐力持续消耗接口。

---

## 四、后续研发铁律（从此前几轮踩坑沉淀）

1. **先审 REFramework 环境，再查单模块日志**：每次分析 `re2_framework_log.txt` 必须先检查开头编译日期/Commit 与全局 `[error]`（`LooseFileLoader`、`create_userdata`、`REManagedObject::release`），绝不只 grep 单个脚本前缀。
2. **禁止 `SKIP_ORIGINAL` 硬冻住主控制器**：所有跨版本新动作必须借壳正式版载体或合法触发 `changeActionRequest`，严禁跳过 `ace.cActionController:update()` 再手搓物理和碰撞。
3. **禁止“剥光 CLIP 后手写帧数机”**：动作转换阶段必须保留并重编 `WpXXCancel` / 触发轨，动作树切换靠 `*_tree.motlist.992` 与 `.motbank.4` 解决。
4. **切副武器即时清理（多武器必需）**：任何武器插件必须把动态 Bank、`Weapon:constraint` 覆写与 HUD 状态封装在 `teardown()` 内，确保主副武器双持切换不串状态、不遗留旧 Hook 开销。
5. **目录红线不变**：游戏运行期间绝不改动游戏目录；[MHWA Material](file:///D:/工程/Wild%20Mods/MHWA%20Material) 保持 100% 只读并随时保证 `selftest 10/10`。
