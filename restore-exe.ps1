$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$parts = @(
    '开机自启管理.exe.base64.txt',
    'base64-tail.txt'
)
$exe = Join-Path $dir '开机自启管理.exe'

$text = ''
foreach ($p in $parts) {
    $path = Join-Path $dir $p
    if (-not (Test-Path -LiteralPath $path)) {
        throw "找不到 base64 文件：$path"
    }
    $text += (Get-Content -LiteralPath $path -Raw) -replace '\s', ''
}

$bytes = [Convert]::FromBase64String($text)
[IO.File]::WriteAllBytes($exe, $bytes)

Write-Output "已还原：$exe"
Write-Output ("大小：" + (Get-Item -LiteralPath $exe).Length + " 字节")
