#requires -Version 5.1
<#
  开机自启管理 - 仅本机使用
  查看 / 启用 / 禁用 / 添加 / 删除 Windows 开机自启项
  覆盖范围：HKCU/HKLM 的 Run 注册表项、当前用户/所有用户的启动文件夹
#>
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic

if ($env:STARTUP_MANAGER_DATA_DIR) {
    $script:BackupRoot = $env:STARTUP_MANAGER_DATA_DIR
} else {
    $script:BackupRoot = Join-Path $PSScriptRoot 'backups'
}
$script:LogPath = Join-Path $script:BackupRoot 'actions.log'
$script:CurrentItems = @()

function Test-IsAdmin {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}
$script:IsAdmin = Test-IsAdmin

function Ensure-BackupRoot {
    if (-not (Test-Path -LiteralPath $script:BackupRoot)) {
        New-Item -ItemType Directory -Path $script:BackupRoot -Force | Out-Null
    }
}

function Write-ActionLog {
    param([string]$Message)
    Ensure-BackupRoot
    $line = "{0}`t{1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}

function Get-ApprovedState {
    param([string]$ApprovedPath, [string]$ApprovedName)
    if ([string]::IsNullOrWhiteSpace($ApprovedPath) -or [string]::IsNullOrWhiteSpace($ApprovedName)) { return $true }
    try {
        if (-not (Test-Path -LiteralPath $ApprovedPath)) { return $true }
        $item = Get-ItemProperty -LiteralPath $ApprovedPath -ErrorAction SilentlyContinue
        if ($null -eq $item) { return $true }
        $prop = $item.PSObject.Properties[$ApprovedName]
        if ($null -eq $prop) { return $true }
        $value = $prop.Value
        if ($null -eq $value) { return $true }
        if ($value -is [byte[]]) { $first = [int]$value[0] } else { $first = [int]$value }
        return ($first -ne 3)
    } catch {
        return $true
    }
}

function Set-ApprovedState {
    param([string]$ApprovedPath, [string]$ApprovedName, [bool]$Enabled)
    if (-not (Test-Path -LiteralPath $ApprovedPath)) {
        New-Item -Path $ApprovedPath -Force | Out-Null
    }
    $bytes = if ($Enabled) { [byte[]](2,0,0,0,0,0,0,0) } else { [byte[]](3,0,0,0,0,0,0,0) }
    New-ItemProperty -LiteralPath $ApprovedPath -Name $ApprovedName -PropertyType Binary -Value $bytes -Force | Out-Null
}

$script:RegRunDefs = @(
    @{ Hive='HKCU'; Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Approved='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Source='注册表(HKCU)' },
    @{ Hive='HKLM'; Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Approved='HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Source='注册表(HKLM)' }
)
$script:FolderDefs = @(
    @{ Hive='HKCU'; Path=(Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'); Approved='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Source='启动文件夹(用户)' },
    @{ Hive='HKLM'; Path=(Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'); Approved='HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Source='启动文件夹(所有用户)' }
)

$script:FriendlyMap = @(
    @{ Pattern='(?i)wallpaper|431960'; Text='Wallpaper Engine 壁纸引擎（Steam 自启）' },
    @{ Pattern='(?i)onedrive'; Text='微软 OneDrive 云盘同步' },
    @{ Pattern='(?i)cloudmusic'; Text='网易云音乐' },
    @{ Pattern='(?i)qqmusic'; Text='QQ音乐' },
    @{ Pattern='(?i)qqnt'; Text='QQ 客户端（NT 版）' },
    @{ Pattern='(?i)mumu'; Text='MuMu 模拟器相关服务' },
    @{ Pattern='(?i)rainmeter'; Text='Rainmeter 桌面小工具/皮肤' },
    @{ Pattern='(?i)microsoftedge|edgeupdate|edge'; Text='Microsoft Edge 浏览器相关启动/更新' },
    @{ Pattern='(?i)hpseu'; Text='惠普系统事件工具（HP SEU）启动器' },
    @{ Pattern='(?i)ace[-_]?tray|anticheat'; Text='游戏防作弊系统托盘程序' },
    @{ Pattern='(?i)rtkaud|realtek'; Text='瑞昱 Realtek 音频服务' },
    @{ Pattern='(?i)securityhealth'; Text='Windows 安全中心' },
    @{ Pattern='(?i)aula|f87'; Text='AULA F87 Pro 键盘驱动/灯效程序' },
    @{ Pattern='(?i)ctfmon'; Text='微软输入法/文本服务' },
    @{ Pattern='(?i)steam'; Text='Steam 游戏平台' },
    @{ Pattern='(?i)discord'; Text='Discord 语音聊天客户端' },
    @{ Pattern='(?i)spotify'; Text='Spotify 音乐客户端' },
    @{ Pattern='(?i)baidunetdisk|baidu'; Text='百度网盘' },
    @{ Pattern='(?i)wechat|weixin'; Text='微信客户端' },
    @{ Pattern='(?i)office|ospp'; Text='Microsoft Office 相关组件' },
    @{ Pattern='(?i)adobe|acrobat|creative'; Text='Adobe 相关程序' },
    @{ Pattern='(?i)nvidia'; Text='NVIDIA 显卡相关服务' },
    @{ Pattern='(?i)radeon|amd'; Text='AMD 显卡相关服务' },
    @{ Pattern='(?i)intel'; Text='Intel 相关服务' }
)

$script:TranslateMap = [ordered]@{
    'Service' = '服务'; 'Launcher' = '启动器'; 'Tray' = '托盘'; 'AutoLaunch' = '自动启动'
    'Client' = '客户端'; 'Update' = '更新'; 'Updater' = '更新程序'; 'Manager' = '管理器'
    'Center' = '中心'; 'Utility' = '工具'; 'Player' = '播放器'; 'Music' = '音乐'
    'Browser' = '浏览器'; 'Security' = '安全'; 'Health' = '健康'; 'Cloud' = '云'
    'Sync' = '同步'; 'Driver' = '驱动'; 'Runtime' = '运行时'; 'Helper' = '助手'
    'Agent' = '代理'; 'Monitor' = '监控'; 'Platform' = '平台'; 'Host' = '宿主'
    'Engine' = '引擎'; 'Tool' = '工具'; 'Background' = '后台'; 'Task' = '任务'
}

function Get-ExePathFromCommand {
    param([string]$Command)
    if ([string]::IsNullOrWhiteSpace($Command)) { return $null }
    $m = [regex]::Match($Command, '"([^"]+\.exe)"', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Command, '([A-Za-z]:\\[^\s"]+\.exe)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Command, '(\S+\.exe)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-FriendlyInfo {
    param([string]$Name, [string]$Command)
    $haystack = "$Name $Command"
    foreach ($entry in $script:FriendlyMap) {
        if ($haystack -match $entry.Pattern) {
            return [pscustomobject]@{ Friendly = $entry.Text; ExePath = (Get-ExePathFromCommand $Command); Original = $entry.Text }
        }
    }
    $exe = Get-ExePathFromCommand $Command
    $original = ''
    if ($exe -and (Test-Path -LiteralPath $exe -ErrorAction SilentlyContinue)) {
        try {
            $vi = (Get-Item -LiteralPath $exe -ErrorAction Stop).VersionInfo
            $original = $vi.FileDescription
            if ([string]::IsNullOrWhiteSpace($original)) { $original = $vi.ProductName }
        } catch {
            $original = ''
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($original)) {
        $translated = $original
        foreach ($key in $script:TranslateMap.Keys) {
            $translated = $translated -replace $key, $script:TranslateMap[$key]
        }
        if ($translated -ne $original) {
            return [pscustomobject]@{ Friendly = $translated; ExePath = $exe; Original = $original }
        }
        return [pscustomobject]@{ Friendly = ("说明：$original" -f $original); ExePath = $exe; Original = $original }
    }
    $base = $Name -replace '\.(exe|lnk|bat|cmd|ps1)$', ''
    $base = $base -replace '[_ -]+', ' '
    $guess = $base
    foreach ($key in $script:TranslateMap.Keys) {
        $guess = $guess -replace $key, $script:TranslateMap[$key]
    }
    if ($guess -ne $base) {
        return [pscustomobject]@{ Friendly = ("推测：$guess" -f $guess); ExePath = $exe; Original = '' }
    }
    return [pscustomobject]@{ Friendly = ("未识别程序：$base" -f $base); ExePath = $exe; Original = '' }
}

function Get-ShortcutCommand {
    param([string]$Path)
    try {
        $shell = New-Object -ComObject WScript.Shell
        $link = $shell.CreateShortcut($Path)
        $target = $link.TargetPath
        if ([string]::IsNullOrWhiteSpace($target)) { return $Path }
        if ($link.Arguments) { return ('"{0}" {1}' -f $target, $link.Arguments) }
        return ('"{0}"' -f $target)
    } catch {
        return $Path
    }
}

function New-StartupItem {
    param($Name, $ApprovedName, $Command, $Source, $Location, $KeyType, $Hive, $RegistryPath, $ApprovedPath, $ShortcutPath, $Enabled, $CanEdit)
    $friendly = Get-FriendlyInfo -Name $Name -Command $Command
    return [pscustomobject]@{
        Name = $Name
        ApprovedName = $ApprovedName
        Friendly = $friendly.Friendly
        ExePath = $friendly.ExePath
        OriginalDesc = $friendly.Original
        Command = $Command
        Source = $Source
        Location = $Location
        KeyType = $KeyType
        Hive = $Hive
        RegistryPath = $RegistryPath
        ApprovedPath = $ApprovedPath
        ShortcutPath = $ShortcutPath
        Enabled = $Enabled
        CanEdit = $CanEdit
    }
}

function Get-StartupItems {
    $items = @()
    foreach ($def in $script:RegRunDefs) {
        try {
            if (-not (Test-Path -LiteralPath $def.Path)) { continue }
            $props = Get-ItemProperty -LiteralPath $def.Path -ErrorAction Stop
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -like 'PS*') { continue }
                $name = $p.Name
                $cmd = [string]$p.Value
                $items += New-StartupItem -Name $name -ApprovedName $name -Command $cmd -Source $def.Source -Location $def.Path -KeyType 'Registry' -Hive $def.Hive -RegistryPath $def.Path -ApprovedPath $def.Approved -ShortcutPath $null -Enabled (Get-ApprovedState -ApprovedPath $def.Approved -ApprovedName $name) -CanEdit (($def.Hive -eq 'HKCU') -or $script:IsAdmin)
            }
        } catch { continue }
    }
    foreach ($def in $script:FolderDefs) {
        try {
            if (-not (Test-Path -LiteralPath $def.Path)) { continue }
            $files = Get-ChildItem -LiteralPath $def.Path -File -ErrorAction Stop | Where-Object { $_.Extension -in @('.lnk', '.bat', '.cmd', '.exe', '.ps1') }
            foreach ($f in $files) {
                $cmd = $f.FullName
                if ($f.Extension -eq '.lnk') { $cmd = Get-ShortcutCommand -Path $f.FullName }
                $items += New-StartupItem -Name $f.BaseName -ApprovedName $f.Name -Command $cmd -Source $def.Source -Location $f.FullName -KeyType 'Folder' -Hive $def.Hive -RegistryPath $null -ApprovedPath $def.Approved -ShortcutPath $f.FullName -Enabled (Get-ApprovedState -ApprovedPath $def.Approved -ApprovedName $f.Name) -CanEdit (($def.Hive -eq 'HKCU') -or $script:IsAdmin)
            }
        } catch { continue }
    }
    return $items | Sort-Object Source, Name
}

function Start-Main {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = '开机自启管理'
    $form.Size = New-Object System.Drawing.Size(1040, 700)
    $form.MinimumSize = New-Object System.Drawing.Size(900, 560)
    $form.StartPosition = 'CenterScreen'
    $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $form.BackColor = [System.Drawing.Color]::FromArgb(250, 251, 252)
    $iconPath = Join-Path $PSScriptRoot 'app.ico'
    if (Test-Path -LiteralPath $iconPath) {
        $form.Icon = New-Object System.Drawing.Icon -ArgumentList $iconPath
    }

    # 用表格布局固定三段高度，彻底避免横幅压住表格
    $layout = New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.ColumnCount = 1
    $layout.RowCount = 3
    $layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 100))) | Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 158))) | Out-Null
    $form.Controls.Add($layout)

    # 顶部横幅
    $top = New-Object System.Windows.Forms.Panel
    $top.Dock = 'Fill'
    $top.BackColor = [System.Drawing.Color]::FromArgb(238, 246, 252)
    $layout.Controls.Add($top, 0, 0)

    $searchPlaceholder = '搜索名称 / 说明 / 命令…'

    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Size = New-Object System.Drawing.Size(44, 44)
    $pic.Location = New-Object System.Drawing.Point(18, 26)
    $pic.SizeMode = 'Zoom'
    if (Test-Path -LiteralPath $iconPath) {
        $pic.Image = (New-Object System.Drawing.Icon -ArgumentList $iconPath).ToBitmap()
    }
    $top.Controls.Add($pic)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = '开机自启管理'
    $lblTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 18, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(24, 62, 92)
    $lblTitle.Location = New-Object System.Drawing.Point(72, 20)
    $lblTitle.AutoSize = $true
    $top.Controls.Add($lblTitle)

    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Text = '仅本机使用  ·  禁用可随时恢复  ·  删除自动备份'
    $lblSub.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $lblSub.ForeColor = [System.Drawing.Color]::FromArgb(96, 118, 134)
    $lblSub.Location = New-Object System.Drawing.Point(74, 57)
    $lblSub.AutoSize = $true
    $top.Controls.Add($lblSub)

    $lblSearch = New-Object System.Windows.Forms.Label
    $lblSearch.Text = '搜索'
    $lblSearch.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $lblSearch.Location = New-Object System.Drawing.Point(710, 36)
    $lblSearch.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
    $lblSearch.AutoSize = $true
    $top.Controls.Add($lblSearch)

    $txtSearch = New-Object System.Windows.Forms.TextBox
    $txtSearch.Size = New-Object System.Drawing.Size(250, 34)
    $txtSearch.Location = New-Object System.Drawing.Point(746, 30)
    $txtSearch.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $txtSearch.ForeColor = [System.Drawing.Color]::FromArgb(150, 160, 168)
    $txtSearch.Text = $searchPlaceholder
    $txtSearch.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
    $top.Controls.Add($txtSearch)

    $btnClearSearch = New-Object System.Windows.Forms.Button
    $btnClearSearch.Text = '✕'
    $btnClearSearch.Size = New-Object System.Drawing.Size(32, 34)
    $btnClearSearch.Location = New-Object System.Drawing.Point(1002, 30)
    $btnClearSearch.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $btnClearSearch.FlatStyle = 'Flat'
    $btnClearSearch.FlatAppearance.BorderSize = 1
    $btnClearSearch.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(205, 216, 225)
    $btnClearSearch.BackColor = [System.Drawing.Color]::White
    $btnClearSearch.ForeColor = [System.Drawing.Color]::FromArgb(110, 125, 138)
    $btnClearSearch.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
    $btnClearSearch.Cursor = 'Hand'
    $top.Controls.Add($btnClearSearch)

    # 主表格：只保留看得懂的四列，技术细节放到下方详情区
    $dgv = New-Object System.Windows.Forms.DataGridView
    $dgv.Dock = 'Fill'
    $dgv.ReadOnly = $true
    $dgv.AllowUserToAddRows = $false
    $dgv.AllowUserToDeleteRows = $false
    $dgv.SelectionMode = 'FullRowSelect'
    $dgv.MultiSelect = $false
    $dgv.RowHeadersVisible = $false
    $dgv.AllowUserToResizeRows = $false
    $dgv.ColumnHeadersVisible = $true
    $dgv.ColumnHeadersHeightSizeMode = 'DisableResizing'
    $dgv.ColumnHeadersHeight = 36
    $dgv.RowTemplate.Height = 32
    $dgv.AutoSizeColumnsMode = 'Fill'
    $dgv.ShowCellToolTips = $true
    $dgv.GridColor = [System.Drawing.Color]::FromArgb(224, 231, 237)
    $dgv.BackgroundColor = [System.Drawing.Color]::White
    $dgv.DefaultCellStyle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
    $dgv.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 3, 6, 3)
    $dgv.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(248, 250, 252)
    $dgv.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(211, 233, 252)
    $dgv.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::FromArgb(20, 50, 75)
    $dgv.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(228, 240, 249)
    $dgv.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(24, 62, 92)
    $dgv.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
    $dgv.ColumnHeadersDefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 0, 0, 0)
    $dgv.EnableHeadersVisualStyles = $false
    $dgv.Columns.Add('Status', '状态') | Out-Null
    $dgv.Columns.Add('Friendly', '中文说明') | Out-Null
    $dgv.Columns.Add('Name', '程序名') | Out-Null
    $dgv.Columns.Add('Source', '来源') | Out-Null
    $dgv.Columns['Status'].FillWeight = 90
    $dgv.Columns['Friendly'].FillWeight = 340
    $dgv.Columns['Name'].FillWeight = 210
    $dgv.Columns['Source'].FillWeight = 150
    $dgv.Columns['Status'].MinimumWidth = 84
    $dgv.Columns['Friendly'].MinimumWidth = 240
    $dgv.Columns['Name'].MinimumWidth = 170
    $dgv.Columns['Source'].MinimumWidth = 130
    $layout.Controls.Add($dgv, 0, 1)

    # 底部：详情区 + 按钮区
    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Fill'
    $bottom.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 249)
    $layout.Controls.Add($bottom, 0, 2)

    $buttons = New-Object System.Windows.Forms.Panel
    $buttons.Dock = 'Bottom'
    $buttons.Height = 72
    $buttons.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 249)
    $bottom.Controls.Add($buttons)

    $detail = New-Object System.Windows.Forms.Panel
    $detail.Dock = 'Fill'
    $detail.BackColor = [System.Drawing.Color]::White
    $bottom.Controls.Add($detail)

    $txtDetail = New-Object System.Windows.Forms.TextBox
    $txtDetail.Multiline = $true
    $txtDetail.ReadOnly = $true
    $txtDetail.BorderStyle = 'None'
    $txtDetail.Dock = 'Fill'
    $txtDetail.BackColor = [System.Drawing.Color]::White
    $txtDetail.ForeColor = [System.Drawing.Color]::FromArgb(55, 75, 90)
    $txtDetail.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
    $txtDetail.Padding = New-Object System.Windows.Forms.Padding(18, 8, 18, 8)
    $txtDetail.Text = '选中一行后，这里会显示完整命令和位置。'
    $detail.Controls.Add($txtDetail)

    function New-NiceButton {
        param([string]$Text, [int]$X, [int]$Y, [int]$W, [System.Drawing.Color]$Back, [System.Drawing.Color]$Fore)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $Text
        $b.Size = New-Object System.Drawing.Size($W, 38)
        $b.Location = New-Object System.Drawing.Point($X, ($Y + 2))
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(205, 216, 225)
        $b.BackColor = $Back
        $b.ForeColor = $Fore
        $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
        $b.UseVisualStyleBackColor = $false
        $b.Cursor = 'Hand'
        $buttons.Controls.Add($b)
        return $b
    }

    $white = [System.Drawing.Color]::White
    $dark = [System.Drawing.Color]::FromArgb(36, 58, 74)
    $btnRefresh = New-NiceButton -Text '刷新' -X 16 -Y 16 -W 82 -Back $white -Fore $dark
    $btnToggle = New-NiceButton -Text '启用 / 禁用' -X 106 -Y 16 -W 112 -Back ([System.Drawing.Color]::FromArgb(214, 234, 250)) -Fore ([System.Drawing.Color]::FromArgb(20, 70, 110))
    $btnDelete = New-NiceButton -Text '删除' -X 226 -Y 16 -W 72 -Back ([System.Drawing.Color]::FromArgb(253, 232, 232)) -Fore ([System.Drawing.Color]::FromArgb(150, 40, 40))
    $btnAdd = New-NiceButton -Text '添加' -X 306 -Y 16 -W 72 -Back $white -Fore $dark
    $btnExport = New-NiceButton -Text '导出列表' -X 386 -Y 16 -W 96 -Back $white -Fore $dark
    $btnBackup = New-NiceButton -Text '备份目录' -X 490 -Y 16 -W 96 -Back $white -Fore $dark
    $btnExit = New-NiceButton -Text '退出' -X 594 -Y 16 -W 72 -Back $white -Fore $dark

    $lblInfo = New-Object System.Windows.Forms.Label
    $lblInfo.AutoSize = $true
    $lblInfo.Location = New-Object System.Drawing.Point(690, 28)
    $lblInfo.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
    $lblInfo.ForeColor = [System.Drawing.Color]::FromArgb(90, 110, 125)
    $buttons.Controls.Add($lblInfo)

    function Load-Items {
        $script:CurrentItems = Get-StartupItems
    }

    function Populate-Grid {
        $keyword = $txtSearch.Text.Trim()
        if ($keyword -eq $searchPlaceholder) { $keyword = '' }
        $dgv.Rows.Clear()
        $visible = @($script:CurrentItems | Where-Object {
            if ([string]::IsNullOrWhiteSpace($keyword)) { return $true }
            $text = "$($_.Friendly) $($_.Name) $($_.Command) $($_.Source) $($_.Location)"
            return ($text.IndexOf($keyword, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
        })
        foreach ($it in $visible) {
            $status = if ($it.Enabled) { '● 已启用' } else { '● 已禁用' }
            $idx = $dgv.Rows.Add($status, $it.Friendly, $it.Name, $it.Source)
            $row = $dgv.Rows[$idx]
            $row.Tag = $it
            if ($it.Enabled) {
                $row.Cells['Status'].Style.ForeColor = [System.Drawing.Color]::FromArgb(24, 128, 56)
            } else {
                $row.Cells['Status'].Style.ForeColor = [System.Drawing.Color]::FromArgb(130, 130, 130)
                $row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(130, 130, 130)
            }
            if (-not $it.CanEdit) {
                $row.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(242, 244, 246)
            }
            $tip = "程序名：$($it.Name)`n说明：$($it.Friendly)`n命令：$($it.Command)`n位置：$($it.Location)"
            if ($it.OriginalDesc -and $it.OriginalDesc -ne $it.Friendly) {
                $tip += "`n原始描述：$($it.OriginalDesc)"
            }
            $row.Cells['Friendly'].ToolTipText = $tip
            $row.Cells['Name'].ToolTipText = $tip
        }
        $enabledCount = @($script:CurrentItems | Where-Object { $_.Enabled }).Count
        $disabledCount = $script:CurrentItems.Count - $enabledCount
        $adminText = if ($script:IsAdmin) { '是' } else { '否，HKLM 只读' }
        $lblInfo.Text = "共 {0} 项（启用 {1} / 禁用 {2}）  |  管理员：{3}" -f $script:CurrentItems.Count, $enabledCount, $disabledCount, $adminText
        Update-Detail
    }

    function Refresh-All {
        Load-Items
        Populate-Grid
    }

    function Show-Error {
        param([string]$Message)
        [System.Windows.Forms.MessageBox]::Show($Message, '错误', 'OK', 'Error') | Out-Null
    }

    function Get-SelectedItem {
        param([bool]$Silent = $false)
        $row = $dgv.CurrentRow
        if ($null -eq $row) {
            if (-not $Silent) { [System.Windows.Forms.MessageBox]::Show('请先选择一个自启项。', '提示') | Out-Null }
            return $null
        }
        return $row.Tag
    }

    function Update-Detail {
        $it = Get-SelectedItem -Silent $true
        if ($null -eq $it) {
            $txtDetail.Text = '选中一行后，这里会显示完整命令和位置。'
            return
        }
        $txtDetail.Text = "程序名：$($it.Name)`r`n说明：$($it.Friendly)`r`n命令：$($it.Command)`r`n位置：$($it.Location)"
    }

    function Toggle-Selected {
        $it = Get-SelectedItem
        if ($null -eq $it) { return }
        if (-not $it.CanEdit) {
            [System.Windows.Forms.MessageBox]::Show('该项位于 HKLM，需要以管理员身份运行启动器才能修改。', '权限不足', 'OK', 'Warning') | Out-Null
            return
        }
        $newEnabled = -not $it.Enabled
        try {
            Set-ApprovedState -ApprovedPath $it.ApprovedPath -ApprovedName $it.ApprovedName -Enabled $newEnabled
            $oldText = if ($it.Enabled) { '启用' } else { '禁用' }
            $newText = if ($newEnabled) { '启用' } else { '禁用' }
            Write-ActionLog ("切换 [{0}] {1} -> {2} (来源: {3})" -f $it.Name, $oldText, $newText, $it.Source)
            Refresh-All
        } catch {
            Show-Error ("切换失败：`n{0}" -f $_.Exception.Message)
        }
    }

    function Remove-Selected {
        $it = Get-SelectedItem
        if ($null -eq $it) { return }
        if (-not $it.CanEdit) {
            [System.Windows.Forms.MessageBox]::Show('该项位于 HKLM，需要以管理员身份运行启动器才能修改。', '权限不足', 'OK', 'Warning') | Out-Null
            return
        }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            ("确定删除自启项 [{0}] 吗？`n说明：{1}`n命令：{2}`n来源：{3}`n`n删除前会自动备份。" -f $it.Name, $it.Friendly, $it.Command, $it.Source),
            '删除自启项', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { return }
        try {
            Ensure-BackupRoot
            $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
            if ($it.KeyType -eq 'Registry') {
                $safeName = $it.Name -replace '[\\/:*?"<>|]', '_'
                $backupPath = Join-Path $script:BackupRoot ("registry-$stamp-$safeName.json")
                $backup = [pscustomobject]@{
                    Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
                    RegistryPath = $it.RegistryPath
                    ValueName = $it.Name
                    ValueData = $it.Command
                }
                $backup | ConvertTo-Json -Depth 4 | Out-File -FilePath $backupPath -Encoding UTF8
                Remove-ItemProperty -LiteralPath $it.RegistryPath -Name $it.Name -Force
                $backupNote = $backupPath
            } else {
                $delDir = Join-Path $script:BackupRoot ("Deleted-$stamp")
                New-Item -ItemType Directory -Path $delDir -Force | Out-Null
                $dest = Join-Path $delDir (Split-Path $it.ShortcutPath -Leaf)
                Move-Item -LiteralPath $it.ShortcutPath -Destination $dest -Force
                $backupNote = $dest
            }
            Write-ActionLog ("删除 [{0}] (来源: {1})，备份: {2}" -f $it.Name, $it.Source, $backupNote)
            [System.Windows.Forms.MessageBox]::Show("已删除并备份到:`n$backupNote", '完成') | Out-Null
            Refresh-All
        } catch {
            Show-Error ("删除失败：`n{0}" -f $_.Exception.Message)
        }
    }

    function Add-Startup {
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Filter = '可执行文件 (*.exe)|*.exe|批处理 (*.bat;*.cmd)|*.bat;*.cmd|所有文件 (*.*)|*.*'
        $ofd.Title = '选择要开机启动的程序'
        if ($ofd.ShowDialog() -ne 'OK') { return }
        $target = $ofd.FileName
        $defaultName = [System.IO.Path]::GetFileNameWithoutExtension($target)
        $name = [Microsoft.VisualBasic.Interaction]::InputBox('请输入自启项名称：', '添加自启项', $defaultName)
        if ([string]::IsNullOrWhiteSpace($name)) { return }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "放置位置：`n`n[是] 注册表 HKCU\Run（推荐）`n[否] 当前用户启动文件夹",
            '添加自启项', 'YesNo', 'Question')
        try {
            if ($answer -eq 'Yes') {
                New-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name $name -Value ('"{0}"' -f $target) -PropertyType String -Force | Out-Null
                $where = 'HKCU\Run'
            } else {
                $startupDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
                if (-not (Test-Path -LiteralPath $startupDir)) {
                    New-Item -ItemType Directory -Path $startupDir -Force | Out-Null
                }
                $lnkPath = Join-Path $startupDir ($name + '.lnk')
                $shell = New-Object -ComObject WScript.Shell
                $link = $shell.CreateShortcut($lnkPath)
                $link.TargetPath = $target
                $link.WorkingDirectory = Split-Path $target -Parent
                $link.Save()
                $where = '启动文件夹'
            }
            Write-ActionLog ("添加 [{0}] -> {1} ({2})" -f $name, $target, $where)
            Refresh-All
        } catch {
            Show-Error ("添加失败：`n{0}" -f $_.Exception.Message)
        }
    }

    function Export-List {
        try {
            Ensure-BackupRoot
            $path = Join-Path $script:BackupRoot ("startup-list-{0}.csv" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
            $script:CurrentItems | Select-Object @{n='状态';e={if ($_.Enabled) { '已启用' } else { '已禁用' }}}, Friendly, Name, Command, Source, Location, Enabled |
                Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8
            [System.Windows.Forms.MessageBox]::Show("已导出到:`n$path", '完成') | Out-Null
        } catch {
            Show-Error ("导出失败：`n{0}" -f $_.Exception.Message)
        }
    }

    $btnRefresh.Add_Click({ Refresh-All })
    $btnToggle.Add_Click({ Toggle-Selected })
    $btnDelete.Add_Click({ Remove-Selected })
    $btnAdd.Add_Click({ Add-Startup })
    $btnExport.Add_Click({ Export-List })
    $btnBackup.Add_Click({
        if (Test-Path -LiteralPath $script:BackupRoot) {
            Start-Process explorer.exe -ArgumentList $script:BackupRoot
        } else {
            [System.Windows.Forms.MessageBox]::Show('备份目录尚不存在。', '提示') | Out-Null
        }
    })
    $btnExit.Add_Click({ $form.Close() })
    $dgv.Add_DoubleClick({ Toggle-Selected })
    $dgv.Add_SelectionChanged({ Update-Detail })
    $txtSearch.Add_Enter({
        if ($txtSearch.Text -eq $searchPlaceholder) {
            $txtSearch.Text = ''
            $txtSearch.ForeColor = [System.Drawing.Color]::FromArgb(30, 50, 65)
        }
    })
    $txtSearch.Add_Leave({
        if ([string]::IsNullOrWhiteSpace($txtSearch.Text)) {
            $txtSearch.Text = $searchPlaceholder
            $txtSearch.ForeColor = [System.Drawing.Color]::FromArgb(150, 160, 168)
        }
    })
    $txtSearch.Add_TextChanged({ Populate-Grid })
    $btnClearSearch.Add_Click({
        $txtSearch.Text = $searchPlaceholder
        $txtSearch.ForeColor = [System.Drawing.Color]::FromArgb(150, 160, 168)
    })

    # 仅供自动化验证使用
    if ($env:STARTUP_MANAGER_AUTOCLOSE_MS) {
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = [int]$env:STARTUP_MANAGER_AUTOCLOSE_MS
        $timer.Add_Tick({ $form.Close() })
        $timer.Start()
    }

    Refresh-All
    [System.Windows.Forms.Application]::Run($form)
}

if ($env:STARTUP_MANAGER_NO_UI -ne '1' -and $MyInvocation.InvocationName -ne '.') {
    Start-Main
}
