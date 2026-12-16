# WB14 接口约定 · v1.2.2 基线

本页描述原生武器插件。以目标分支的源代码和实测为准。先查调用点和返回值，避免从名称猜测 SDK 接口。

## 归属与生命周期

| 接口 | 触发时机和要求 |
|---|---|
| `mod.register_weapon(p)` | [player.lua](../src/core/player.lua) 以数字 `wp_type` 为键。`id` 用小写 wpNN，`name` 和 `name_zh` 供展示。只注册一次，代码放在局部 do 块中，防止拼接后变量泄漏。 |
| `p.install(m)` | 可选，在注册阶段调用。猎人此时可能尚未存在。不要在此附加动作库或每次切换重新装钩子。 |
| `p.on_activate(m)` | 猎人和武器缓存更新后执行。绑定本次对象、检验依赖，成功才将 `p.ready` 置真。之后由 L0 交接储备。 |
| `p.on_tick(m,now)` | [lifecycle.lua](../src/lifecycle.lua) 调用，仅当前活动插件。`now` 为秒。校验 owner、暂停、帐篷和就绪状态，读取已有输入缓冲。 |
| `p.on_boost_start(m)` / `p.on_boost_end(m,reason)` | 手动重开会直接收到新的开始通知，不保证中间先结束。一次性音效、模型和事件按 serial 去重。 |
| `p.on_teardown(m,reason)` | 换武器、对象失效和关停都需幂等清理。取消本插件的待处理请求、恢复速度与约束、释放引用、重置 ready。L0 依 owner 拆卸动作库。 |
| `p.draw_menu(m,t)` | 可选。只做设置展示。输入读取与扣费不要放在绘制回调。 |

## 输入和扣费

1. 通过 `m.input.peek()` 查看，按语义类型 `m.input.consume("boost")` 或 `consume("driver")` 成功后处理一次。保留改键、控制器预设、菜单拦截和组合键优先级。避免抢占游戏普通按键。键鼠单键用 `hotkey.get(slot,wpId)` 读取武器覆盖，缺省回退通用设置。手柄通过 `input.pad_chords(...,wpId)` 按武器读取配置，缺省回退通用规则。手柄预设 4 使用按位 1、2、4、8，分别对应切换冲刺、锁定目标、收刀或冲刺、重置视角或道具选择。驱动保留双攻击要求。
2. 手动增幅通过 `m.boost.can_activate()` 和 `m.boost.activate(reason)`。已开启时按一次立即消费下一豆，旧时长舍弃；长按不能重复扣。无整豆则保留原计时。已增幅的普通派生不得再次调用 activate。无手动退款。`deactivate(false,reason)` 只用于明确结束。
3. [状态机](../src/boost/state.lua) 持有储备上限 300、每豆 100、基础 25 秒、强化持续与暂停规则。活动计时独立于命中回能，切武器只交接储备。不要另写时钟或在插件中直接赋值 `reserve/remaining/serial`。测试可显式设置初始状态。
4. 读取 `m.boost.current()`、`m.boost.is_active()`，区分 inactive、active、ending。结束收尾不能开启新派生。托管武器由 `weapon_host` 调用自己的状态适配器，避免在原生状态上重复结算。

## 动作、打击和表现

- [动作库池](../src/core/motion_banks.lua) 的 `m.motion_banks.attach(m.cache.motion,familyKey,bankPath,{bankID},p.id)` 使用本次所有者。资源、空闲库号和 motion ID 需有证据。加载失败时退出本次请求，不替换原招。不要复制 wp10 的库号。
- [播放器](../src/core/motion_player.lua) 的 `m.motion_player.play(spec)` 返回成功时可能仅进入等待。参考 [wp10 的 play_ex](../src/weapons/wp10_insect_glaive.lua) 设置 `bank_id/mot_id/stage/end_frame/carrier/can_enter/on_entered/on_finished`。首次启动若有动画，进入确认后才扣费，取消、拒绝或超时不得扣费。旧回调必须核对动作和当前 owner。
- `p.get_damage_mod(m,hit,atk,boosted)` 对不属于本招的命中返回 nil；已验证的修正可返回含 `mv_scale` 或 `hitstop_map` 的表，参照 [damage.lua](../src/combat/damage.lua)。`p.on_attack_hit(m,hit,act)` 不能重复结算共享命中回能。按 DEMO 核对分段、伤害、体力、卡肉，无额外全局强化。
- `p.is_offset_window(m,act,cat,idx,short,frame)` 返回是否处于已验证抵消窗口，`p.on_offset_success(m,act,frame)` 仅处理成功事件。无证据不要自行添加霸体或无敌。
- 共享增幅条、护腕、音效、镜头规则优先扩展 `presentation.lua`、`boost_audio.lua`、`gauntlet_model.lua` 和现有 UI。D2D 未就绪时不能抢先绘制简易条。引擎调用只作用于本地猎人。
- 热路径避免写盘、反复反射查找、全骨骼遍历和重复建库。记录冷启动、连续播放、切换及退出耗时。连续十次操作可用 P99 ≤ 2 ms、无新增 >100 ms 停顿作回归目标；离线模拟不能代替测量。

## 自查

`check` 和 `existing` 只覆盖各自测试。新增有条件的派生须补一正一反、长按与松手、受击取消、动作失败及换武器用例。各级都不修改原始 PAK、EXE、存档，不接入联机、认证或反作弊。共用能力不足时先说明缺口，补 L0 接口和三武器回归，再接插件。
