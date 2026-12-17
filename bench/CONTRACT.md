# L0 观察 SDK 2.0.0-rc.2 接口

[玩家版](../docs/L0_PLAYER.md)的内置武器使用独立构建。下文只描述观察 SDK。

本阶段开放只读观察。新插件可以核对武器切换、按键、原生储备和状态变化。动作请求、扣费、计时、命中结算与护腕接管尚未开放。需要这些能力时在接入记录里注明缺口，保留 Draft。

[盾斧 CB07](../docs/CB07.md) 通过已有武器引擎维护兼容路径。它的手势、显示和特效代码不向二代观察器开放。以[双刀](../docs/wp02.md)为例，rc.2 新增可空的动作和动画字段，回调形式和只读权限保持不变。已有 alpha.2 清单按[开发指南](GUIDE.md#迁移已有观察器)迁移。

## 注册和版本

运行 [生成器](GUIDE.md) 后，`src/native2/weapons/wpNN.json` 与同目录的 Lua 模块配对。下例只说明文件格式。

```json
{
  "id": "wp00",
  "module": "wp00_sample.lua",
  "sdk": "2.0.0-rc.2",
  "hud": "GUI025000",
  "bracer_animation": false
}
```

- `id` 必须与文件名和实测武器类型一致。范围 wp00 至 wp13。wp03、wp09、wp10 已由内置观察器占用。
- 预发布 SDK 精确匹配 [build.py](../build.py) 的 `L0_SDK_VERSION`。构建器收集全部清单，在动画选择器初始化前注册，入口只有一份。旧 `WEAPON_REGISTRY` 和 `SDK_VERSION=1.0.0` 仅服务历史兼容构建。
- 自研武器统一使用新版 GUI025000。当前只能读取 HUD 模式，不能由模式推断画面可见。插件无绘制入口，不提供 D2D 回退。
- `bracer_animation` 表示武器是否自带护腕动画。没有填 `false`，由 L0 等待通用资源可用。有则填 `true`，默认保留自带。F9 可保存切换偏好，只有自带动画可安全停用、通用方就绪时才允许切换。布尔声明本身无法关闭武器动画。武器招式始终归武器。

## 回调

模块返回一个函数。示例统计新按下的增幅键。

```lua
return function(state, sample)
    state.last_gauge = sample.gauge
    if sample.boost_pressed then
        state.presses = (state.presses or 0) + 1
    end
end
```

[宿主](../src/native2/sdk.lua) 只向函数传入本武器的诊断表和本次采样的标量副本。函数不持有猎人对象。用 `state` 保存小量可序列化的数据，勿缓存跨武器或跨角色状态。诊断读取位置为 `wb14_l0_native2_status.json` 的 `observers.wpNN`。状态随公共诊断刷新，未承诺每帧落盘。

| 字段 | 语义与限制 |
|---|---|
| `weapon`、`time` | 当前武器编号与本次更新的进程时钟秒数。不可当作原生增幅倒计时。 |
| `frame_index` | 本次脚本运行的 UpdateBehavior 回调编号。每次更新递增，暂停或无角色也计数。不能换算为渲染帧、动作帧或真实时长。 |
| `epoch`、`continuous` | 同一猎人、状态对象、原生能力和武器的连续观察区间。区间内回调编号相邻，时钟间隔在 0 至 0.25 秒内。中断或重开存疑会更换区间，首条样本为 `false`，并重建 `state`。 |
| `gauge`、`condition`、`active` | 每次更新重新读取储备与状态，状态值 0 为空闲，1 为激活。其他值停止回调。 |
| `transition` | `idle` 空闲、`activated` 观察到开启、`active` 持续激活、`ended` 结束、`attached` 接入时已激活、`uncertain` 证据中断、`restarted` 原生回执确认重开。 |
| `serial` | 本次运行中确认的激活序号。连续观察到 0 → 1，或持续激活且收到连续递增一次的可信回执时分配。空闲、半途接入或证据不足时为空。 |
| `request` | 仅本次更新的请求结果。当前包在有效非太刀输入沿返回 `unavailable`，无请求时为空。太刀始终由 1.15 处理。 |
| `hud_mode` | 最近可读取的 GUI025000 模式，可能为空。 |
| `boost_pressed`、`driver_pressed`、`dodge_pressed` | 本次输入更新的按下沿，包含对应键鼠和手柄配置。只证明观察到了输入。 |
| `action_seq` | 观察模式按动作对象或名称变化更新。同名同对象重入可能无法识别。不能替代连续帧编号或增幅重开序号。 |
| `weapon_drawn` | 在可信增幅区间内，收刀为 `false`，拔刀且动作有效为 `true`。缺少证据时为空。 |
| `action_name`、`action_category`、`action_index` | 当前基础动作的短名、类别和编号。只有动作对象和名称与采集输入时一致，才能取得。 |
| `motion_bank`、`motion_id`、`motion_frame` | 第 0 层动作库号、动画编号和当前动画帧。缺层、访问异常、失效引用或无效数值会丢弃整组字段。 |
| `motion_continuous` | 连续两次有效拔刀采样的控制器、动作组件、第 0 层及激活序号都一致。允许招式发生变化，不能据此推断击中。 |

只有注册了观察器、处于已确认的增幅区间且没有等待回执时，宿主才检查动作层。层数须为正整数。对象身份只用于宿主内部比对，回调只收到标量副本。比较前后动作时同时核对 `continuous`、`epoch`、`frame_index`、`serial` 与 `motion_continuous`。缺失字段立即作废，不能沿用上一帧。

默认单按 G 对应 `boost_pressed`，单按 Z 对应 `driver_pressed`。观察器只接收输入沿。玩家版的拔刀、武器出招和扣费仍在各武器路径内处理。

仅对本地有效猎人和已启用的当前武器回调。暂停、帐篷、菜单、改键或原生能力不可用时停止观察并清除本次状态。切换、失控与卸载同样清理。回调异常会记录错误并停用该插件，重新切入再初始化。

## L0 内部请求和回执

[宿主](../src/native2/boost.lua) 在同一更新内先读原生能力，再处理一次新按下的 `driver` 或 `boost`，两者同时出现时前者优先。内部 `mod.boost.request(kind, mod.frame.index)` 校验武器归属、当前编号、可操作状态、输入沿与重复请求。旧编号、按住未松、菜单和失控均不能提交。太刀拒绝注册适配器。

`mod.boost.current()` 给宿主返回本次快照副本或空值与原因，`mod.boost.is_active()` 只认可当前有效采样。武器观察器只能读取上表中的字段。参数等附加诊断通常间隔 0.2 秒，GUI025000 约 1 秒刷新，条件变化可提前读取。计时器对象不能提供经验证的剩余秒数。

内部 `mod.native2.register_boost_adapter(id, adapter)` 仅供受信的原生实现。每个武器只登记一次。`activation_id(snapshot)` 必须从原生系统读取非负整数，每次实际激活或重开递增一。状态先变为激活而回执编号未变时，暂停提交，随后递增一次的回执归属于此次开启。回执缺失、倒退、跳号不能证明重开。无可信回执时，储备下降等可疑变化会使序号失效。

`submit(kind, snapshot)` 明确返回 `true` 只表示已提交（`submitted`）。拒绝、异常和无法确认分别记作 `rejected`、`adapter_error` 和 `unconfirmed`。本包没有实机适配器，测试替身仅存在于离线用例。

## 从 SDK 1.x 迁移

| 旧依赖 | 当前处理 |
|---|---|
| 在 `WEAPON_REGISTRY` 加项、手工注册、修改测试分派 | 用 `new` 创建清单、模块、用例和报告。迁移已有提交时先在干净功能分支生成，再移入可复用代码。 |
| `input.peek/consume`、`boost.activate` | 只观察输入沿和 `request` 结果。插件不能提交原生请求。 |
| `boost.current/state`、固定消耗和时长 | 读取上表的原生样本。计时、消费、回复与等级由原生系统裁决。 |
| `stats.perf.ticks`、增幅 `serial`、动作进入钩子 | 用 `epoch`、`continuous`、`frame_index` 和可空的 `serial`。动作进入和严格动作帧判定仍需独立验证。 |
| 自建 HUD、生成护腕、注册音画钩子 | 交给 L0 管理公共资源，只声明已核实的能力。 |

构建时的静态检查用于发现误用，无法隔离任意 Lua。审阅陌生代码后再运行。不要访问游戏写入接口、自建结算或重新挂接旧太刀。
