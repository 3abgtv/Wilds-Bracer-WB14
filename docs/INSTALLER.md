# WB14 安装与卸载助手

[下载 Windows x64 版](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.3/WB14-Setup-2.0.0-rc.3-win-x64.zip) · [独立 SHA-256](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.3/WB14-Setup-2.0.0-rc.3-win-x64.zip.sha256) · [rc.3 发布页](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v2.0.0-rc.3) · [玩家说明](L0_PLAYER.md)

助手 1.0.0 内含发布页上的 **WB14 L0 2.0.0-rc.3 玩家包**。该版本仍是单人测试候选。使用 Windows x64 和 .NET Framework 4.8，无需 Python。程序未签名，请先核对来源和校验值。下载目录中可用 PowerShell 计算压缩包摘要，与旁边的 `.sha256` 比对。

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath '.\WB14-Setup-2.0.0-rc.3-win-x64.zip'
```

## 选择安装目录

1. 退出游戏，备份现有模组和配置。通过 Fluffy 等管理器安装过 WB14 时，先从原管理器停用。独立武器入口、观察 SDK、EntryTrace 和玩家版应分开使用。
2. 将压缩包解压到游戏目录以外，双击 `WB14-Setup.exe`。助手读取 Steam 库和正式版清单，只有一个候选时自动进行只读检查。助手不自动联网、不启动游戏，也不申请提权。
3. **可以直接点击“游戏目录”输入框，手填或粘贴自己的绝对路径，按回车检查。** 也可用“浏览”或拖入文件夹、`MonsterHunterWilds.exe`。支持中文、空格及资源管理器“复制文件地址”产生的外层双引号。无须先自动识别成功。改动路径会清空原检查结果和修复选项。
4. 请选同时含有 `MonsterHunterWilds.exe` 和 `re_chunk_000.pak` 的游戏根目录。助手会读取程序和资源包头，拒绝盘符根目录、相对路径、网络路径以及指向其他位置的符号链接、目录联接。使用本地真实目录。

## 选择要修复的内容

双击“检查结果”中的一项查看路径和说明。勾选“显示全部玩家文件”可展开完整清单。**点击操作按钮先显示预览**，核对游戏目录、文件名、替换范围及备份位置后再确认。未确认时不改游戏。修改过程中不要启动游戏或同时运行其他模组管理器。

| 检查项 | 可选操作及边界 |
|---|---|
| WB14 玩家文件 | 按发布版 SHA-256 核对 245 个运行文件。`modinfo.ini` 只供模组管理器使用。点击“安装 / 修复”补齐缺失文件，已有同版文件保留。遇到不同版本或手改内容，核实归属后可勾选“备份并替换不同的玩家文件”。 |
| Ascendance Long Sword 1.15 | 校验 30 个运行文件，来源为[【MHWs】太刀玩家有福了，最好的凌越太刀MOD](https://www.bilibili.com/video/BV12hUAzbEvK/)。在“修复选项”指定原作者的 1.15 FMM ZIP，核验整包和各文件摘要后只补缺。已修改的配置保留。已有二进制文件不匹配时停止混装。 |
| [REFramework](https://github.com/praydog/REFramework) | 检查游戏根目录的 `dinput8.dll`。若缺失，可提供已核验的本地 DLL 或含一份目标 DLL 的 ZIP。 |
| [REFramework-D2D](https://github.com/cursey/reframework-d2d) | 可选，用于数字和盾斧覆盖层。检查 `reframework/plugins/reframework-d2d.dll`，同样可由本地 DLL 或 ZIP 补齐。 |
| 松散文件加载 | 检查 `re2_fw_config.txt` 中的 `LooseFileLoader_Enabled`。明确勾选后才更新或添加开关，原配置存在时先备份。重复定义、格式或编码异常时请在 REFramework 内核对。 |

**不附带第三方原件。** 点击“复制来源”获取项目地址。留空时不补对应前置。助手只自动安装摘要已核验的文件，已存在的前置文件不覆盖。遇到其他合法版本时请参照原作者说明自行确认。前置 4/4 表示含可选 D2D 在内的四项静态核验通过，无法由此判断当前游戏版本能否实际加载。

仅补依赖用“只修复前置”。“安装 / 修复”同时处理选定的前置和 WB14。若出现“写入已完成，仍有项目需要核对”，请先查看结果，尤其是完整 1.15 和 REFramework。不要同时叠装发布页上的手动玩家包。

## 卸载和恢复

- 使用原 Windows 用户检查同一目录，选择“卸载 WB14”。默认只移除助手安装且内容未变的文件，按已验证的备份恢复安装前被替换的内容。同版手动安装文件默认保留。如需一起卸载，在“修复选项”中显式勾选包括手动安装文件，仍须匹配此版入口或引擎。
- 改动过的资源保留。若统一入口或盾斧引擎内容不同，先备份个人修改，核实并恢复对应的一对脚本，再卸载。助手不清空目录，不删除个人配置、存档、其他模组、共享前置或加载开关。
- 执行失败时会尝试撤回本次操作。若断电或强制关闭，在游戏退出后用原用户重新检查原目录，点击“撤回未完成操作”。恢复前再次核对目标文件及备份。文件已被第三方更改时保留现场，不会用备份强行覆盖。
- 记录和备份按用户及目录隔离，在 `%LOCALAPPDATA%\WB14\Installer\profiles`。安装记录由 Windows 当前用户保护，备份文件保留原始内容。移动游戏、切换账户或清理本机记录前请先完成卸载或恢复。

## 故障与完整日志

界面右上角可随时在空闲时“导出完整日志”，另存为新的 `.log` 文件。每次启动也会自动写入 `%LOCALAPPDATA%\WB14\Installer\logs`，不可用时尝试 `%TEMP%\WB14\logs`。两处都无法写入时禁止更改游戏。日志包含目录、逐项摘要、前置状态、操作预览、备份位置、执行与撤回结果及捕获到的异常堆栈。**分享前请检查用户名和本机路径。** 助手不自动上传日志。

| 现象 | 处理 |
|---|---|
| 自动识别失败或存在多个库 | 手填正式版目录或粘贴游戏 EXE 路径，再检查。 |
| 检查提示旧入口 | 在原模组管理器停用对应脚本后再检查，不要直接删除整份 `autorun`。 |
| 版本未核验 | 可以查看日志中的实际摘要。助手不会自动替换现有 DLL。 |
| 文件被占用或预览已过期 | 正常退出游戏及其他写入工具，重新检查并核对预览。 |
| 备份损坏、撤回受阻 | 保留现场、日志和整个该目录的备份记录，先核对提示的文件。 |

## 命令行与维护

双击打开图形界面。带参数时使用命令行，输出为 UTF-8。在 PowerShell 中可用 `Start-Process` 等待 WinForms 程序退出并重定向输出。示例只读，使用新的日志文件名。

```powershell
$game = Read-Host '填写游戏根目录'
$report = Join-Path $env:TEMP ('WB14-scan-' + [guid]::NewGuid().ToString('N') + '.log')
$proc = Start-Process -FilePath '.\WB14-Setup.exe' -ArgumentList ('scan --game "' + $game.Trim('"').TrimEnd('\') + '"') -RedirectStandardOutput $report -Wait -PassThru
Get-Content -LiteralPath $report -Encoding UTF8
$proc.ExitCode
```

`scan` 只读。`install`、`repair`、`deps`、`uninstall`、`recover` 默认预览，明确添加 `--apply` 才执行。`--game` 指定游戏目录或 EXE，省略时要求唯一 Steam 候选。安装和修复可加 `--asc`、`--ref`、`--d2d` 及 `--loader`。`--replace` 限安装和修复玩家文件，`--include-existing` 只限卸载。退出码 0 表示所选操作正常完成，1 表示异常，2 表示仍有待核对或保留项，3 表示本次操作被阻止。

构建与回归使用 Windows x64、.NET Framework C# 编译器和 Python 3.12+。将发布页的原始玩家 ZIP 和 `manifest.json` 放在同一输入目录，脚本验证其固定 SHA-256。示例在仓库根执行。

```powershell
$player = Join-Path (Read-Host '填写本地输入目录') 'WB14-L0-2.0.0-rc.3.zip'
python -B tests/check_installer.py --player "$player" --preview
python -B tools/build_installer.py --player "$player"
```

可向测试脚本同时提供 `--ascendance`、`--ref` 和 `--d2d` 三个本地输入，补测真实前置的安装与保留。已有固定基线时加 `--hud02` 和对应 ZIP 路径，验证只升级两份 Lua，并在卸载后逐项比对原目录。测试在临时模拟目录内进行，覆盖目录变更、仅预览、备份、拒绝越界、日志导出、失败和跨进程恢复。请保持游戏关闭。构建输出在 `dist/installer/<摘要前缀>/`，包含助手 ZIP 及独立校验值。只提交源码和测试，不提交二进制文件、第三方原件或本机日志。
