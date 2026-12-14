param([string]$ApplicationPath = (Join-Path $PSScriptRoot '../../../../CloudGameShare'))

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path -LiteralPath $ApplicationPath).Path
$taskDirectory = Join-Path $projectRoot 'artifacts/local-provisioning'
$source = (Resolve-Path -LiteralPath 'D:\SteamLibrary').Path
$target = '/mnt/cloudgameshare-steam-library'
New-Item -ItemType Directory -Path $taskDirectory -Force | Out-Null
$pidFile = Join-Path $taskDirectory 'steam-library-mount.pid'
if (Test-Path -LiteralPath $pidFile) {
    $mountPid = [int](Get-Content -LiteralPath $pidFile)
    $existing = Get-CimInstance Win32_Process -Filter "ProcessId = $mountPid" -ErrorAction SilentlyContinue
    if ($existing.Name -eq 'minikube.exe' -and $existing.CommandLine.Contains("${source}:$target")) {
        Write-Output "Steam library mount is already running (PID $mountPid)."
        exit 0
    }
}
$process = Start-Process -FilePath (Get-Command minikube).Source -ArgumentList @(
    'mount', '-p', 'cloudgameshare-gpu', '--uid=1000', '--gid=1000', '--options=ro', "`"${source}:$target`""
) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $taskDirectory 'steam-library-mount.log') `
    -RedirectStandardError (Join-Path $taskDirectory 'steam-library-mount.err.log')
$process.Id | Set-Content -LiteralPath $pidFile
Write-Output "Started read-only Steam library mount (PID $($process.Id)). Keep it running while game sessions use the library."
