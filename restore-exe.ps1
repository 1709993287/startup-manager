$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$b64 = Join-Path $dir '开机自启管理.exe.base64.txt'
$exe = Join-Path $dir '开机自启管理.exe'

if (-not (Test-Path -LiteralPath $b64)) {
    throw "找不到 base64 文件：$b64"
}

$text = Get-Content -LiteralPath $b64 -Raw
$text = $text -replace '\s', ''
$bytes = [Convert]::FromBase64String($text)
[IO.File]::WriteAllBytes($exe, $bytes)

Write-Output "已还原：$exe"
Write-Output ("大小：" + (Get-Item -LiteralPath $exe).Length + " 字节")
