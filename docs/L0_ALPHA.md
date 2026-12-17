# WB14 L0 2.0.0-alpha.1

本版用于开发和离线验证。独立构建只含版本说明和一份观察脚本。请勿叠装到已有 WB14 环境。太刀仍由完整 Ascendance 1.15 负责，仓库不分发其引擎或资源。

## 构建和验证

在干净检出的仓库根目录使用 Python 3.12。构建只依赖标准库，模拟需装好 `bench/requirements.txt` 中的 Lua 运行时。

```powershell
python -B build.py --l0
python -B tests/check_l0_alpha.py
python -B bench/kit.py audit
python -B bench/wb.py existing l0
python -B bench/selftest.py --l0
```

- 产物为 `dist/WB14-L0-2.0.0-alpha.1.zip`。观察包使用 [SDK 2.0.0-alpha.1](../bench/CONTRACT.md)。原有 1.0.0 版 SDK 仅保留历史兼容路径。观察包清单必须与预发布 SDK 精确匹配。
- [新增武器](../bench/GUIDE.md)使用 `bench/wb.py new wpNN slug`，新增模块自动编入统一观察包。`check wpNN` 直接执行该包的入口。检测到任一旧独立武器包或旧统一包时，观察包自动退出。
- 直接运行打包后的入口，在 Lua 5.1 和 5.4 分别模拟太刀、盾斧、操虫棍开局。检查切换、暂停、帐篷、失控、卸载、收刀输入观测、禁用或缺失的能力、按键隔离、动画切换失败及恢复。太刀只模拟 1.15 暴露的状态接口，未加载旧太刀。
- `existing l0` 和 `selftest.py --l0` 另行回归原有盾斧、操虫棍和公共代码。使用经核验的基线 ZIP 时，运行 `python -B bench/wb.py existing l0 --release <zip>`、`python -B bench/selftest.py <zip> --l0` 和 `python -B bench/kit.py pack l0 <zip> --ci`。仅从托管引擎中执行盾斧。只用 `build.py --l0` 生成本版开发包。

## 当前边界

- 启动后等待本地猎人稳定，按武器注册观察器。读取猎人的原生能力、参数、状态变化及 GUI025000 模式。状态文件 `wb14_l0_native2_status.json` 的 `native2.latest` 为当前采样，`native2.events` 最多保存 48 条记录。对象编号只在单次运行内有效。计时对象存在不等于知道剩余时间。
- F9 为默认设置键，冲突时可自动调整。键鼠与手柄配置独立保存在 `wb14_l0_native2_config.json`，用于识别输入。此次不安装动作钩子，不下发动作，不修改 1.15 的收刀起手、长按松开或派生，不额外扣费或自建计时。
- 所有自研武器统一使用新版原生 GUI025000。观察包只读其状态，不加载旧战斗 HUD，也不创建第二份 UI。盾斧、操虫棍仅接入观察，不据采样推断画面可见或跨武器激活成功。

## 通用护腕动画

武器插件可用 `bracer_animation` 声明能力。值为 `false` 时使用可用的通用动画，`true` 时保护不可单独关闭的自带动画。可切换插件提供 `ready(id)` 和 `set_enabled(id, on)`。未登记能力的其他武器保持原状。

`mod.native2.animation.provide_common(adapter)` 注册唯一通用提供方。其 `set_enabled(id, on, resources)` 接收展开、循环、回收三个动作名和动作库路径。只管理护腕，武器招式始终归武器。默认优先自带，F9 可按武器请求通用动画，偏好保存在 `wb14_native2_animation.json`。仅在能力可读、空闲、未暂停且离开帐篷时尝试切换。接口须明确返回 `true`，停用失败时阻止叠播。切武器、失控或卸载时释放。

本版没有实机通用动画提供方，也没有已验证的太刀动画关闭接口。偏好与实际来源分别显示。未启用实验模型创建、音效或特效。此前的创建崩溃尚未确认根因。

## 实机验收仍待完成

1. 保留完整 1.15，核对收刀静止与移动起手、长按松开和后续派生。
2. 分别从盾斧、操虫棍进入，核对跨武器储备、激活、计时、回复、界面和重载。操虫棍收刀 Z 与训练场招式名仍需单独验收。
3. 单独验证通用护腕模型稳定性和动画接管可逆性，再验证特效与音效。实机前先备份并演练恢复。开发包不改动已有安装。
