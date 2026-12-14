param([string]$ApplicationPath = (Join-Path $PSScriptRoot '../../../../CloudGameShare'), [switch]$Worker)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path -LiteralPath $ApplicationPath).Path
$taskDirectory = Join-Path $projectRoot 'artifacts/local-provisioning'
New-Item -ItemType Directory -Path $taskDirectory -Force | Out-Null
if ($Worker) {
    while ($true) {
        & kubectl --context cloudgameshare-gpu port-forward --address=127.0.0.1 --pod-running-timeout=30s `
            service/cloudgameshare-local-stardew 18080:8080 18081:8081
        Start-Sleep -Seconds 2
    }
}

$pidFile = Join-Path $taskDirectory 'steam-desktop-worker.pid'
if (Test-Path -LiteralPath $pidFile) {
    $forwardPid = [int](Get-Content -LiteralPath $pidFile)
    $existing = Get-CimInstance Win32_Process -Filter "ProcessId = $forwardPid" -ErrorAction SilentlyContinue
    if ($existing.CommandLine -and $existing.CommandLine.Contains((Split-Path -Leaf $PSCommandPath)) -and $existing.CommandLine.Contains('-Worker')) {
        Write-Output 'Steam desktop forwarding is already running at http://localhost:18080.'
        exit 0
    }
}
$process = Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList @(
    '-NoProfile', '-File', "`"$PSCommandPath`"", '-ApplicationPath', "`"$projectRoot`"", '-Worker'
) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $taskDirectory 'steam-desktop-worker.log') `
    -RedirectStandardError (Join-Path $taskDirectory 'steam-desktop-worker.err.log')
$process.Id | Set-Content -LiteralPath $pidFile
Write-Output 'Started reconnecting desktop forwarding at http://localhost:18080.'
