# 开机自启管理（Startup Manager）

一个纯本地、绿色单文件的 Windows 开机自启管理工具。双击 `开机自启管理.exe` 即可查看和管理开机启动项，**无需安装、无需管理员权限、不联网**。

## 功能

- 查看 `HKCU` / `HKLM` 的 `Run` 注册表项，以及当前用户 / 所有用户的启动文件夹
- **启用 / 禁用**启动项：通过 Windows 的 `StartupApproved` 机制实现，不删除原配置，随时可恢复
- **添加 / 删除**启动项：删除前自动备份到本机数据目录
- **中文说明**：内置常见软件映射，并读取 exe 文件描述做英译中，不认识的程序也能看到路径提示
- 搜索过滤、详情面板、导出 CSV、一键打开备份目录
- 单文件绿色版：运行时释放到 `%LOCALAPPDATA%\StartupManagerPortable\`，不依赖原工作区

## 下载与还原 exe

GitHub 仓库不直接存放二进制文件，而是把 exe 编码成两个文本片段：`开机自启管理.exe.base64.txt` 和 `base64-tail.txt`，并附还原脚本。

**方式一：双击还原脚本（推荐）**

1. 下载 `restore-exe.ps1`、`开机自启管理.exe.base64.txt` 和 `base64-tail.txt`，放在同一目录
2. 右键 `restore-exe.ps1` → 使用 PowerShell 运行
3. 同目录会生成 `开机自启管理.exe`，双击即可使用

如果右键没有 PowerShell 选项，也可以在该目录打开 PowerShell 执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\restore-exe.ps1
```

**方式二：手动还原**

```powershell
powershell -ExecutionPolicy Bypass -Command "$a=(Get-Content '.\开机自启管理.exe.base64.txt' -Raw);$b=(Get-Content '.\base64-tail.txt' -Raw);$t=($a+$b)-replace '\s','';[IO.File]::WriteAllBytes('开机自启管理.exe',[Convert]::FromBase64String($t))"
```

## 从源码重新构建

源码包括：

- `StartupManager.ps1`：主程序（WinForms 界面 + 启动项管理逻辑）
- `Launcher.cs`：C# 单文件启动器，内嵌脚本和图标并释放到本机
- `build-exe.ps1`：编译脚本，生成 `开机自启管理.exe`

在装有 .NET Framework 4.x 的 Windows 上执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\build-exe.ps1
```

生成的 exe 默认输出到桌面，可修改 `build-exe.ps1` 里的 `$out` 变量改变位置。

## 系统要求

- Windows 10 / 11（自带 PowerShell 5.1 与 .NET Framework）
- 不需要管理员权限；`HKLM` 启动项在无管理员权限时为只读

## 隐私与安全

- 程序完全离线运行，不联网、不上传任何数据
- 所有修改记录在数据目录的 `backups\actions.log`
- 因未做代码签名，部分电脑首次运行可能提示"未知发布者"，右键属性解除锁定即可

## 许可

仅供个人学习与本机管理使用。
