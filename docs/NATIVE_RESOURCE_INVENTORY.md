# WB14 原生表现层资源依赖清单（v1.1.2）

> 历史资料，保留当时的验证范围。当前开发和验收请参阅 [L0 玩家版](L0_PLAYER.md)、[L0 观察 SDK](L0_ALPHA.md) 与 [盾斧兼容候选](CB07.md)。

> 说明：本清单严格区分 **已验证（Verified）**、**推断（Inferred）** 与 **待验证（Pending Live Test）**。
> 所有资源均计划从本地 Beta 包（`E:\SteamLibrary\steamapps\common\MonsterHunterWildsBetatest\`，只读）及本地正式版（`E:\SteamLibrary\steamapps\common\MonsterHunterWilds\`，只读模板）确定性提取与重编译，**不复制、不运行、不分发**任何第三方 DLL（`hid.dll`、`AscendanceLongSword.dll`、`UserDataExtension.dll`）或第三方 PAK。

---

## 一、正式版兼容性与核心架构结论（已验证）

1. **正式版原生控制类缺失（已验证）**：
   - 本地正式版 `MonsterHunterWilds.exe` 中 `GUI025000` / `app.GUI025000` / `Gauntlet` 字符串出现次数均为 **`0`**（而 `GUI020000` 出现 `1` 次）。
   - 参考包 `GUI025000.pfb.18`（497 B）中的第 4 个组件类型为 `0x8bcf8ce0`（`Murmur3_32("app.GUI025000") == 0x8bcf8ce0`），该类在参考包中由第三方 C++ DLL（`AscendanceLongSword.dll`）与 `UserDataExtension.dll` 注入注册。
   - **Pure-Lua 无 DLL 替代方案（已验证原理 / 实机渲染待验证）**：构建只含 `via.GameObject` (`0xc902a417`) + `via.Transform` (`0xdfac3046`, Retail CRC `0x4fededa7`) + `via.gui.GUI` (`0x25f55eb4`, Retail CRC `0xd8e3657b`) 的纯净 Prefab `wb_boost/hud/wb14_hud_gui025000.pfb.18`，绑定 `GUI/ui020000/ui025000/ui025000.gui`，由 WB14 L0 `native_hud.lua` 通过 `via.gui.GUI -> get_View()` 驱动原生控件，不依赖 `app.GUI025000` 或 `UserDataExtension.dll`。
2. **正式版 PAK 零冲突（已验证）**：
   - 对比正式版 349,386 条 PAK hash 与拟释放资源路径：`ui025000`、护腕 `it5104_0000`、`11_pl_gauntlet_*`、`wb14_gauntlet.sbnk`、`wb14_hud_gui025000.sbnk`、`wb_boost/*` 均 **无任何正式版条目冲突**（`tex000103_mm0_imlm1`、`mat020015_0`、`mat990001_0`、`uvs029900`、`lib000200` 等共享依赖保留使用正式版原包，不覆盖原版文件）。
3. **版本格式兼容结论（已验证）**：
   - `.pfb`：Beta 与正式版同为 `.18`，但 `via.Transform` 等组件 RSZ CRC 在 Beta (`0x6a8f5ada`) 与正式版 (`0x4fededa7`) 不同，需以正式版 Prefab 采样真实 CRC。
   - `.gui`：Beta 为 `GUIR 950041`（内置 `CLIP v95`），正式版为 `GUIR 850041`（内置 `CLIP v85`），须离线确定性降版编译并通过共享文件（`imageplane_1920x1080.gui` / `fade.gui` / `ui020000.gui`）黄金对照自检。
   - `.mesh`：版本号同为 `.241111606`，但 Beta 主文件在 `+0x28` 多出一组 8 字节 `0xFFFFFFFFFFFFFFFF` 占位，导致正式版引擎读取 `+0x28` 偏移表时发生 `0xc0000005`（`MonsterHunterWilds.exe+0x0aa27fe5` `mov r9,[rcx]`）崩溃。`convert_beta_mesh_to_retail` 已将 `+0x20` 清零并将 `+0x30..+0xB8` 与 LOD 偏移表整体前移 8 字节；经 73 个 Beta/正式版同尺寸公共 `.mesh.241111606` 黄金比对验证 **73/73 完全 0 字节差异**；同时 `streaming/.../*.mesh.241111606` 经 25/25 黄金比对字节完全一致。
   - `.mdf2`：同为 `.45`（`Base_Equip.mmtr` 与 `Base_Equip_VectorEmit.mmtr` 均存在于正式版，且 `it5104` 材质参数名全集存在于正式版 `Base_Equip.mmtr`）。
   - `.tex`：同为 `.241106027`（主包 + `streaming/` 高分辨率流式贴图）。
   - `.motlist`：Beta `it5104_0000_0` 为 `.motlist.1296`（内含 `mot v1134`），正式版为 `.motlist.992`（`mot v932`），需离线编译为 `.992` 并通过 `build_motlist_clip.parse_motlist_992` 校验。
   - `.efx`：Beta `11_pl_gauntlet_*.efx.6227468` 与正式版格式 `.5571972` 对 `11_pl_gauntlet_000` 验证 **0 字节差异**。
   - `.sbnk`：Beta 与正式版同为 Wwise `BKHD v145`（`soundlib` 动态加载）。

---

## 二、优先级 1：原生增幅 HUD（`GUI025000` / `ui025000.gui`）

| 逻辑资源 / 用途 | 本地来源路径 / Hash (Beta) | 大小 (Beta) | 正式版冲突 | 打包目标路径 (`natives/stm/...`) | 状态 |
|---|---|---:|---|---|---|
| 原生 GUI 定义 (`GUIR`) | `natives/stm/gui/ui020000/ui025000/ui025000.gui.950041` (`664a44a09dbffc5b`) | 534,276 B | 无 | `gui/ui020000/ui025000/ui025000.gui.850041` | 已验证（待转 850041 + 实机） |
| 材质 | `gui/ui_material/ui020000/mat025000_0.mdf2.45` (`9b2303b0e3f42901`) | 1,578 B | 无 | `gui/ui_material/ui020000/mat025000_0.mdf2.45` | 已验证 |
| UI 图集基础贴图 | `gui/ui_texture/tex020000/tex025000_0_imlm4.tex.241106027` (`bf59a99725b73eed`) | 344,176 B | 无 | `gui/ui_texture/tex020000/tex025000_0_imlm4.tex.241106027` | 已验证 |
| UI 多通道遮罩 0 | `gui/ui_texture/tex020000/tex025000_mm0_imlm4.tex.241106027` (`0d442dcca3aade0d`) | 12,376 B | 无 | `gui/ui_texture/tex020000/tex025000_mm0_imlm4.tex.241106027` | 已验证 |
| UI 多通道遮罩 2 | `gui/ui_texture/tex020000/tex025000_mm2_imlm4.tex.241106027` (`dc4185a129cb6bac`) | 41,048 B | 无 | `gui/ui_texture/tex020000/tex025000_mm2_imlm4.tex.241106027` | 已验证 |
| UI 多通道遮罩 3 | `gui/ui_texture/tex020000/tex025000_mm3_imlm4.tex.241106027` (`9a11e071dac0a2dd`) | 12,376 B | 无 | `gui/ui_texture/tex020000/tex025000_mm3_imlm4.tex.241106027` | 已验证 |
| UI UV 切片表 | `gui/ui_texture/tex020000/uvs025000.uvs.8` (`70b597d3af92c7c1`) | 1,576 B | 无 | `gui/ui_texture/tex020000/uvs025000.uvs.8` | 已验证 |
| GUI 文本 | `gamedesign/text/gui/msggui025000_mr.msg.23` (`e59af7ab6896f8b5`) | 1,822 B | 无 | `gamedesign/text/gui/msggui025000_mr.msg.23` | 已验证 |
| 无 DLL 挂载 Prefab | 由正式版 `gui020000.pfb.18` 移除 `app.*` 行为脚本编译生成 | — | 无 | `wb_boost/hud/wb14_hud_gui025000.pfb.18` | 推断（待实机验证绘制） |
| 正式版共享 UI 依赖 | `lib000200.gui.850041` / `mat020015_0.mdf2.45` / `mat990001_0.mdf2.45` / `uvs029900.uvs.8` / `tex000103_mm0_imlm1.tex.241106027` / `mas990010_0.mmtr` | — | 已存在正式版 | 不打包（复用正式版） | 已验证 |

### 已提取控件路径（来自 `ui025000.gui.950041`）
- `/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll`
- `/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_GaugeMain`
- 面板名清单：`PNL_Timer`、`PNL_MiniBoostGauge`、`PNL_TimeFew`、`PNL_StateAll`、`PNL_Gauge`、`PNL_Core`、`PNL_Symbol` 等（精确脚本控制字段待实机或反射探测验证）。

---

## 三、优先级 2：增幅护腕实体模型与特效（`it5104_0000` + `pl_gauntlet`）

| 逻辑资源 / 用途 | 本地来源路径 / Hash (Beta) | 大小 (Beta) | 正式版冲突 | 打包目标路径 (`natives/stm/...`) | 状态 |
|---|---|---:|---|---|---|
| 护腕 Mesh (Main) | `art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606` (`2c02f17a695c9918`) | 131,968 B | 无 | `art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606` | 已验证（已转正式版头，73/73 黄金 0 差异） |
| 护腕 Mesh (Streaming) | `streaming/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606` | 2,088,208 B | 无 | `streaming/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606` | 已验证（25/25 黄金 0 差异） |
| 护腕材质 MDF2 | `art/model/item/it51/04/0000/it5104_0000_0.mdf2.45` (`2ce92e7f484bfac2`) | 27,160 B | 无 | `art/model/item/it51/04/0000/it5104_0000_0.mdf2.45` | 已验证 |
| 贴图 x6 (Base) | `it5104_0000_0_{albd,atos,fl_msk3,nrro,ve_msk3,detail_msk4}.tex.241106027` | 3,160 / 1,088 B | 无 | `art/model/item/it51/04/0000/textures/...` | 已验证 |
| 贴图 x6 (Streaming) | `it5104_0000_0_{albd,nrro,atos,detail_msk4,fl_msk3,ve_msk3}.tex.241106027` | 2.8M / 2.8M / 360K / 704K / 360K / 360K | 无 | `streaming/art/model/item/it51/04/0000/textures/...` | 已验证 |
| 护腕 Motbank | `motion/gimmick/itemmodel/it5104_0000/it5104_0000.motbank.4` (`70ce79f35167c729`) | 218 B | 无 | `motion/gimmick/itemmodel/it5104_0000/it5104_0000.motbank.4` | 已验证 |
| 护腕 Motlist | `motion/gimmick/itemmodel/it5104_0000/it5104_0000_0/it5104_0000_0.motlist.1296` (`54653cd188978afc`) | 7,528 B | 无 | `motion/gimmick/itemmodel/it5104_0000/it5104_0000_0/it5104_0000_0.motlist.992` | 已验证（转 .992） |
| 护腕 EFX x5 | `art/vfx/effecteditor/player/pl_cm/pl_gauntlet/11_pl_gauntlet_{000,001,002,010,020}.efx.6227468` | 10K~25K | 无 | `art/vfx/effecteditor/player/pl_cm/pl_gauntlet/11_pl_gauntlet_{000,001,002,010,020}.efx.5571972` | 已验证（与正式版同构） |
| 护腕 EPV Prefab | Beta `epvr_hm_gauntlet.pfb.18` (`679fea93eb22a023`) + 正式版 `EPVStandardData` CRC | ~5 KB | 无 | `wb_boost/gauntlet/wb14_epvr_gauntlet.pfb.18` | 已验证结构 |
| 护腕实体 Prefab | `via.GameObject`+`Transform`+`Mesh`+`Motion`+`TreeLayer`+`ObjectEffectManager2`（正式版 CRC） | ~2 KB | 无 | `wb_boost/gauntlet/wb14_gauntlet.pfb.18` | 推断（待实机挂点测试） |

- 挂点与骨骼提示（来自 `epvr_hm_gauntlet.pfb.18` & `it5104_0000_0.mesh`）：
  - 猎人左前臂挂点：`L_ForearmTwist_HJ_02`（回退候选：`L_Forearm`、`L_Hand`）。
  - 护腕内部动画槽：`0 = it5104_0000_0_000`（展开）、`1 = it5104_0000_0_001_Loop`（循环常驻）、`2 = it5104_0000_0_002`（收起）。

---

## 四、优先级 3：完整事件音效系统（`Human_Common_Gauntlet` + `UI025000`）

| 逻辑资源 / 用途 | 本地来源路径 / Hash (Beta) | 大小 (Beta) | 正式版冲突 | 打包目标路径 (`natives/stm/...`) | 状态 |
|---|---|---:|---|---|---|
| 护腕公共音效库 | `natives/stm/sound/wwise/human_common_gauntlet.sbnk.1.x64` (`bbdb42171c5f6840`) | 898,647 B | 无（重命名为 `wb14_gauntlet` 并刷新 BKHD BankID） | `sound/wwise/wb14_gauntlet.sbnk.1.x64` | 已验证 |
| 护腕 `SoundBankListData` | 克隆 `ls_gauntlet_v1.user.3` 正式版结构 | 342 B | 无 | `wb_boost/sound/wb14_gauntlet.user.3` | 已验证 |
| HUD 2.0 音效库 | `natives/stm/sound/wwise/gui_cmn_2_00_00.sbnk.1.x64` | 927,251 B | 无（重命名为 `wb14_hud_gui025000` 并刷新 BKHD BankID） | `sound/wwise/wb14_hud_gui025000.sbnk.1.x64` | 已验证 |
| HUD `SoundBankListData` | 克隆 `ls_gauntlet_v1.user.3` 正式版结构 | 346 B | 无 | `wb_boost/sound/wb14_hud_gui025000.user.3` | 已验证 |

### 已验证 TriggerId / Wwise EventId 对照表（来自 Beta `HunterCmnGauntlet_TriggerInfoListData.user.3` 与 `ui025000_GUITriggerData.user.3` + `GuiCmn_2_00_00_TriggerInfoListData.user.3`）

| 分类 | TriggerId | EventId | 备注 / 已有映射 |
|---|---:|---:|---|
| 护腕激活手臂动作 | `0x83c38017` | `0x9beb3ebb` | `on_arm`（挂点 `L_ForearmTwist_HJ_02` hash `0x28a88b85`） |
| 护腕解除手臂动作 | `0x3d1a2ecb` | `0xffecdbb4` | `off_arm`（挂点 `0x28a88b85`） |
| 护腕激活闪光瞬态 | `0x7d430135` | `0x19a77cd8` | `on_flash`（含 Wwise SwitchContainer） |
| 护腕解除闪光（主/停止） | `0x7b59e949` | `0xefc541e0` / `0x174ec55d` | `off_flash` / `off_stop` |
| 护腕能量充能 / 脉冲 | `0x7542822e` / `0x479a7be1` | `0xa7c7f47d` / `0xf4a0010b` | 额外护腕事件 |
| UI025000 Trigger #1..#5 | `0xff685958` / `0xb8643065` / `0x8e91796d` / `0x9bbe4915` / `0x8391a859` | `0x7aad86c6` / `0xe4c37977` / `0xfc380403` / `0xf053b95a` / `0xaa36cbfc` | 来自 `ui025000_GUITriggerData`（对应 `UI_Type 0..4`） |

---

## 五、备份与回滚说明

- 改造前完整备份已落盘至：`wb14/dist/backup-v1.1.1-20261215-181828/`（含 `sha256_manifest.json` 校验）。
- 若需回滚至 v1.1.1，在游戏未运行时使用 `tools/stage_local.py --uninstall` 后安装备份目录中的 `WB14-AllWeapons-Fluffy.zip` 即可恢复原状。
