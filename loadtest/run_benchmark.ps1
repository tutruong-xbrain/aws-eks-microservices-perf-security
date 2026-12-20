<#
.SYNOPSIS
  One-command external Locust benchmark runner & off-cluster evidence exporter for A0-A3.
.EXAMPLE
  .\loadtest\run_benchmark.ps1 -Config a0 -Users 100 -TargetUrl "http://host.docker.internal:8080" -DurationSec 360
#>
param(
  [Parameter(Mandatory=$true)][ValidateSet("A0","A1","A2","A3")][string]$Config,
  [Parameter(Mandatory=$true)][int]$Users,
  [Parameter(Mandatory=$true)][string]$TargetUrl,
  [int]$SpawnRate = 10,
  [int]$DurationSec = 360,
  [switch]$Snapshot
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot/../scripts/cluster-common.ps1"
$repoRoot = $Root
$Config = $Config.ToUpperInvariant()
$outDir = Join-Path $repoRoot "evidence\$Config\u$Users/$([datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$t0 = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
Write-Host "=== Starting benchmark: config=$Config users=$Users duration=${DurationSec}s target=$TargetUrl ===" -ForegroundColor Cyan

function Save-Snapshot([string]$Stage) {
    $path = "$outDir/$Stage.txt"
    Invoke-Checked kubectl get nodes -o 'custom-columns=NAME:.metadata.name,PODS:.status.allocatable.pods,CPU:.status.allocatable.cpu' | Set-Content $path
    Invoke-Checked kubectl -n $Namespace get pods -o wide | Add-Content $path
    Invoke-Checked kubectl -n $Namespace get hpa | Add-Content $path
    Invoke-Checked kubectl top nodes | Add-Content $path
}
if ($Snapshot) {
    $null = Get-LabOutputs
    Save-Snapshot before
}
# Run Locust headless outside EKS via Docker (exports stats CSV directly to evidence/)
docker run --rm `
  --add-host=host.docker.internal:host-gateway `
  -v "${PSScriptRoot}:/mnt/locust:ro" `
  -v "${outDir}:/mnt/out" `
  locustio/locust:2.32.2 `
  -f /mnt/locust/locustfile.py `
  --headless `
  --host $TargetUrl `
  --users $Users `
  --spawn-rate $SpawnRate `
  --run-time "${DurationSec}s" `
  --csv /mnt/out/locust `
  --csv-full-history

$code = $LASTEXITCODE
$t1 = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
"T0=$t0`nT1=$t1`nCONFIG=$Config`nUSERS=$Users`nTARGET=$TargetUrl`nEXIT=$code" | Out-File -FilePath "$outDir\window.txt" -Encoding utf8

if ($Snapshot) { Save-Snapshot after }
if ($code -ne 0 -or !(Test-Path "$outDir/locust_stats.csv")) { throw "Benchmark failed. Inspect $outDir." }
Write-Host "Evidence saved in $outDir."
