param(
    [string]$ApplicationPath = (Join-Path $PSScriptRoot '../../../../CloudGameShare'),
    [string]$KubeContext = 'cloudgameshare-gpu',
    [int]$Port = 18082,
    [switch]$Worker
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path -LiteralPath $ApplicationPath).Path
$taskDirectory = Join-Path $projectRoot 'artifacts/local-provisioning'
New-Item -ItemType Directory -Path $taskDirectory -Force | Out-Null
if ($Port -lt 1 -or $Port -gt 65535 -or $KubeContext -notmatch '^[a-zA-Z0-9._-]+$') {
    throw 'Provide a valid port and a simple Kubernetes context name.'
}
if ($Worker) {
    while ($true) {
        & kubectl --context $KubeContext --namespace kube-system port-forward --address=127.0.0.1 `
            --pod-running-timeout=30s service/traefik "${Port}:80"
        Start-Sleep -Seconds 2
    }
}

$pidFile = Join-Path $taskDirectory "session-gateway-$Port.pid"
if (Test-Path -LiteralPath $pidFile) {
    $forwardPid = [int](Get-Content -LiteralPath $pidFile)
    $existing = Get-CimInstance Win32_Process -Filter "ProcessId = $forwardPid" -ErrorAction SilentlyContinue
    if ($existing.CommandLine -and $existing.CommandLine.Contains((Split-Path -Leaf $PSCommandPath)) `
        -and $existing.CommandLine.Contains('-Worker') -and $existing.CommandLine.Contains("-KubeContext $KubeContext")) {
        Write-Output "Session gateway is already running on 127.0.0.1:$Port."
        exit 0
    }
}
& kubectl --context $KubeContext --namespace kube-system get service traefik -o name
if ($LASTEXITCODE -ne 0) { throw "Enable Traefik first: minikube -p $KubeContext addons enable traefik" }
$listener = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($listener) { throw "Port $Port is already in use. Choose another port and update SESSION_ROUTING_BASE_URL." }
$process = Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList @(
    '-NoProfile', '-File', "`"$PSCommandPath`"", '-ApplicationPath', "`"$projectRoot`"", '-KubeContext', $KubeContext, '-Port', $Port, '-Worker'
) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $taskDirectory "session-gateway-$Port.log") `
    -RedirectStandardError (Join-Path $taskDirectory "session-gateway-$Port.err.log")
$process.Id | Set-Content -LiteralPath $pidFile
Write-Output "Started shared session gateway on 127.0.0.1:$Port. Session URLs are returned by the gaming-session API."
