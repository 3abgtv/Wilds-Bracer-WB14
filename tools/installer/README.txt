WB14 安装与卸载助手 1.0.0
适用于《怪物猎人 荒野》Windows x64 正式版，内含 WB14 L0 2.0.0-rc.3 玩家包

开始前
请先退出游戏，保留配置与已有模组的备份。若通过 Fluffy 等管理器安装了
WB14，请先在原管理器中停用它。不要同时安装观察 SDK 和玩家版。
助手离线运行，需要 Windows 的 .NET Framework 4.8，无需 Python。程序未签名。
请从项目发布页下载并核对压缩包旁的 .sha256。解压至游戏目录以外再运行。

安装和检查
1. 双击 WB14-Setup.exe。助手尝试识别 Steam 正式版并只读检查。
2. 可直接在“游戏目录”中手填或粘贴绝对路径，按回车检查。也可点击“浏览”
   或把文件夹、MonsterHunterWilds.exe 拖进输入框。支持中文、空格和外层双引号。
   目标目录应同时含 MonsterHunterWilds.exe 与 re_chunk_000.pak。
3. 双击检查项查看详情。245 个玩家文件来自本次发布的同一份玩家包。
   缺失文件可直接补齐。内容不同的文件默认不替换，核实归属后才能勾选替换。
4. 如需补前置，请在“修复选项”中选择本地来源。留空就不安装对应前置。
   点击“只修复前置”或“安装 / 修复”，核对目录、文件列表和备份位置后确认。
   如果前置没有全部核验，请先阅读检查结果，再决定是否进游戏。

依赖获取
助手不含第三方原件，也不会自动联网或启动游戏。可用“复制来源”获取链接。
  Ascendance Long Sword 1.15  使用原作者的 1.15 FMM ZIP
  【MHWs】太刀玩家有福了，最好的凌越太刀MOD
  https://www.bilibili.com/video/BV12hUAzbEvK/
  REFramework  选择 dinput8.dll 或只含一份目标 DLL 的 ZIP
  https://github.com/praydog/REFramework
  REFramework-D2D  可选，支持数字与盾斧覆盖层
  https://github.com/cursey/reframework-d2d
仅支持补齐缺失且摘要已核验的前置。现有 DLL 和 1.15 配置不会被替换。
其他版本请按原作者说明自行核对安装。需加载松散资源时，可勾选启用选项。
助手先备份现有 re2_fw_config.txt，再更新 LooseFileLoader_Enabled。

卸载与恢复
再次检查同一目录，点击“卸载 WB14”并查看预览。默认只处理本用户通过助手
安装的文件，还原被替换的原文件。手动安装的同版本文件需另行勾选才会移除。
个人配置、存档、共享前置和加载设置保留。若两个关键脚本被修改，请先备份并核对。
写入中断时助手尝试撤回。强制关闭后请用同一 Windows 用户打开助手，
选回原目录并按提示撤回未完成操作。遇到外部改动时先保留现场和日志。

日志与备份
点击“导出完整日志”另存为新的 .log 文件。默认保存在
%LOCALAPPDATA%\WB14\Installer\logs
若无法创建默认日志，尝试使用 %TEMP%\WB14\logs。
安装记录与备份在 %LOCALAPPDATA%\WB14\Installer\profiles，请勿提前删除。
日志可能包含本机用户名、目录、文件名和错误堆栈，分享前请先检查隐私。

玩家说明、命令行参数与故障处理
https://github.com/OranImp/Wilds-Bracer-WB14/blob/main/docs/INSTALLER.md
https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v2.0.0-rc.3
