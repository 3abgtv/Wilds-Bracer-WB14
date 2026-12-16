# 参与 WB14 开发

从最新 `main` 建立功能分支，向 `OranImp/Wilds-Bracer-WB14:main` 提 PR。`main` 受保护，变更须通过 PR、至少一人批准、`regression` 检查通过并与主线同步，解决所有对话后才能合并。主线禁止强推和删除。工作台工具和 L0 已随主线提供。`bench` 分支保留面向贡献者的入口和示例，若两个分支版本不同，以目标主线中的工具和 SDK 为准。无需把 bench 分支合入你的 PR。

## 先认领

查 [14 把武器](docs/registry/weapons.csv) 和[现有 Issue](https://github.com/OranImp/Wilds-Bracer-WB14/issues)，用[认领表单](https://github.com/OranImp/Wilds-Bracer-WB14/issues/new?template=claim.yml)写明范围。现有武器允许按不同问题并行协作。Issue 不会自动锁定武器。主负责人在 PR 中更新表格，协作者和分工记在关联 Issue。

- `open` 尚未接入，`claimed` 有人负责，`review` 等待评审，`active` 已接入并开放改进。已接入不代表完成实机验收。
- 认领行填 `@GitHub用户名`、纯数字 Issue 编号、具体范围。认领或送审状态必须填全。交接时同步更新 Issue 和表格。
- 数字 ID 依据项目现有对照排列。新插件仍需核对本机 `get_WeaponType()`，不要把 Xlsx/CSV 的分表序号当作武器编号。

## 一份 checkout 的最短路径

在自己的 Fork、从上游 main 派生的功能分支中，使用 Python 3.12。以下均在仓库根运行。Windows 可使用 PowerShell。

```powershell
python -m venv .venv
$py = ".\.venv\Scripts\python.exe"
& $py -m pip install -r bench/requirements.txt
& $py -B bench/wb.py demo
& $py -B bench/wb.py existing
& $py -B bench/kit.py audit
```

- **新增武器**　`new wpNN slug` 只执行一次，再运行 `check wpNN`。见[详细生成和提交过程](bench/GUIDE.md)。
- **优化太刀、盾斧或虫棍**　见[现有武器回归和修改](bench/EXISTING.md)。不要改被忽略的生成文件。
- **资源登记、数值查询、独立打包、实机调试**　见[开发工具手册](bench/DEVELOP.md)和[L0 接口](bench/CONTRACT.md)。
- **用 Agent 开发**　将[工作说明](AGENTS.md)和目标、证据一起提供给 Agent。

## 验收

[WB14 工作流](.github/workflows/wb14.yml)在 main 和 bench 的 push、目标为这两个分支的 PR、手动运行时执行。使用 GitHub 托管 runner、只读仓库权限和固定哈希的公开基线，验证注册、Lua、自动生成、兼容性、托管引擎和独立打包。不上传成品、不创建 Release。对未提交的私有资源会标记跳过打包，维护者需补本地证据。CI 成功不代表自动合并或实机通过。

使用 [PR 清单](bench/PR.md)，说明实际执行和未验证项。禁止提交游戏资源原件、未授权的第三方工程、存档、私有配置、密钥或本地路径。只做单人测试，不得修改原始游戏文件、认证和联机限制。

## 开源许可

WB14 自有源代码、SDK、开发工具、示例和配套文档采用 [MIT 许可证](LICENSE)。提交贡献时，请确认你有权按 MIT 许可提供相关内容，并保留原有版权与许可声明。

游戏原始或转换资源、第三方 MOD 代码与素材、字体及外部数据仍遵循各自的授权条款。仓库引用这些内容或将其打入 Fluffy 安装包，不会将它们重新授权为 MIT。再分发前请分别核对来源与许可。
