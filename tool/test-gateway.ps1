#requires -Version 7.0
# Rebuild an isolated, loopback-only gateway from a local linyu-server checkout.
[CmdletBinding()]
param(
    [string] $ServerPath = "$PSScriptRoot/../../linyu-server",
    [string] $DesktopPath
)

$ErrorActionPreference = 'Stop'
$server = (Resolve-Path -LiteralPath $ServerPath).Path
$mobile = (Resolve-Path -LiteralPath "$PSScriptRoot/..").Path
$previousCode = $env:LINYU_TEST_CODE
$previousMode = $env:GIN_MODE
$previousClient = $env:LINYU_CLIENT_PATH
$desktop = if ($DesktopPath) { (Resolve-Path -LiteralPath $DesktopPath).Path }
$work = Join-Path $mobile ".dart_tool/gateway-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $work | Out-Null
$proc = $null
Push-Location $server
try {
    $source = (Resolve-Path 'linyu-gateway/pkg/gateway/gateway.go').Path
    $text = Get-Content -LiteralPath $source -Raw
    $binding = 'fmt.Sprintf(":%d"'
    if (!$text.Contains($binding)) { throw 'Check gateway bind expression before testing.' }
    $patched = Join-Path $work 'gateway.go'
    $text.Replace($binding, 'fmt.Sprintf("127.0.0.1:%d"') | Set-Content $patched -Encoding utf8NoBOM
    @{Replace=@{$source=$patched}} | ConvertTo-Json | Set-Content "$work/overlay.json" -Encoding utf8NoBOM
    go build -overlay "$work/overlay.json" -o "$work/linyu-test.exe" .
    if ($LASTEXITCODE) { throw 'Gateway build failed' }
    Set-Location -LiteralPath $work
    $jwt=[guid]::NewGuid().ToString('N')
$code=Get-Random -Minimum 100000 -Maximum 999999
@"
server:
  port: 29876
  route-prefix: /api
  node-id: 3
jwt:
  secret: $jwt
  expire-hours: 2
email:
  fixed-code: "$code"
cache:
  type: otter
  otter:
    capacity: 10000
rdb:
  type: sqlite
  sqlite:
    db-path: ./db
    db-name: mobiletest
storage:
  type: local
  space-quota: 1073741824
  local:
    base-url: http://127.0.0.1:29876
    file-path: ./storage
event-bus:
  type: local
vector:
  type: chromem
  chromem:
    path: ./vector
"@|Set-Content ./config.yml -Encoding utf8NoBOM
    $env:GIN_MODE = 'release'
    $proc = Start-Process -WindowStyle Hidden -FilePath "$work/linyu-test.exe" -WorkingDirectory $work -ArgumentList @(
        '-config','config.yml','-locales',"`"$server/assets/locales`"",'-email-templates',"`"$server/assets/email_templates`""
    ) -PassThru -RedirectStandardOutput "$work/output.log" -RedirectStandardError "$work/error.log"
    for ($i = 0; $i -lt 15; $i++) {
        if ($proc.HasExited) { throw "Gateway failed, check $work/error.log" }
        $listener = Get-NetTCPConnection -OwningProcess $proc.Id -State Listen -ErrorAction SilentlyContinue
        if ($listener.LocalAddress -eq '127.0.0.1' -and $listener.LocalPort -eq 29876) { break }
        Start-Sleep -Milliseconds 500
    }
    if ($i -eq 15) { throw 'Gateway did not start on 127.0.0.1:29876' }
    Set-Location -LiteralPath $mobile
    $env:LINYU_TEST_CODE = $code
    $env:LINYU_CLIENT_PATH = $desktop
    flutter test --no-pub --reporter expanded test/live_test.dart
    if ($LASTEXITCODE) { throw 'Integration tests failed' }
} finally {
    if ($null -ne $proc -and !$proc.HasExited) {
        $proc.Kill()
        $proc.WaitForExit()
    }
    $env:LINYU_TEST_CODE = $previousCode
    $env:GIN_MODE = $previousMode
    $env:LINYU_CLIENT_PATH = $previousClient
    Pop-Location
}
