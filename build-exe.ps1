$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Join-Path $dir 'Launcher.cs'
$ps1 = Join-Path $dir 'StartupManager.ps1'
$ico = Join-Path $dir 'app.ico'
$out = 'C:\Users\li\Desktop\开机自启管理.exe'

$cscCandidates = @(
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe',
    'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe'
)
$csc = $cscCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $csc) { throw '未找到 .NET 编译器' }

$compilerArgs = @(
    '/target:winexe',
    ('/out:' + $out),
    ('/win32icon:' + $ico),
    '/r:System.dll',
    '/r:System.Windows.Forms.dll',
    ('/resource:' + $ps1 + ',StartupManager.ps1'),
    ('/resource:' + $ico + ',app.ico'),
    $src
)

& $csc @compilerArgs
if ($LASTEXITCODE -ne 0) { throw '编译失败，退出码：' + $LASTEXITCODE }
Write-Output ('EXE=' + $out)
Write-Output ('SIZE=' + (Get-Item -LiteralPath $out).Length)
