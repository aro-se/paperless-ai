<#
    paperless-ai-batch.ps1

    Fährt einen kompletten Stapellauf hoch und danach wieder sauber herunter:
      1. Ollama starten (nur falls nicht schon aktiv)
      2. warten, bis die API antwortet
      3. paperless-ai auf M920Q1 starten
      4. Fortschritt verfolgen, bis nichts mehr passiert
      5. Container stoppen
      6. Ollama stoppen, damit das VRAM fürs Zocken frei ist

    Aufruf:  .\paperless-ai-batch.ps1
             .\paperless-ai-batch.ps1 -KeepOllama     (Ollama am Ende laufen lassen)
             .\paperless-ai-batch.ps1 -StopOnly       (nur herunterfahren)
#>

param(
    [switch]$KeepOllama,
    [switch]$StopOnly,
    [int]$IdleMinutes = 3
)

$ErrorActionPreference = 'Stop'

$OllamaExe = "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe"
$Server    = 'm920q'
$Container = 'paperless-ai'
$ApiUrl    = 'http://127.0.0.1:11434/api/version'
$LogDir    = Join-Path $env:LOCALAPPDATA 'paperless-ai-batch'

function Write-Step($text) { Write-Host "`n=== $text ===" -ForegroundColor Cyan }
function Write-Ok($text)   { Write-Host "  $text" -ForegroundColor Green }
function Write-Info($text) { Write-Host "  $text" -ForegroundColor Gray }

function Test-OllamaUp {
    try   { $null = Invoke-WebRequest -Uri $ApiUrl -UseBasicParsing -TimeoutSec 3; return $true }
    catch { return $false }
}

function Stop-Everything {
    Write-Step 'Herunterfahren'
    ssh $Server "docker stop $Container" 2>&1 | Out-Null
    Write-Ok "Container $Container gestoppt"

    if ($KeepOllama) {
        Write-Info 'Ollama bleibt auf Wunsch aktiv'
    } else {
        Get-Process 'ollama', 'ollama app' -ErrorAction SilentlyContinue | Stop-Process -Force
        Write-Ok 'Ollama beendet - VRAM ist frei'
    }

    $vram = (nvidia-smi --query-gpu=memory.used --format=csv,noheader) -replace '\s',''
    Write-Info "VRAM jetzt: $vram"
}

if ($StopOnly) { Stop-Everything; return }

# ---------------------------------------------------------------- Ollama ----
Write-Step 'Ollama'
if (Test-OllamaUp) {
    Write-Ok 'lief bereits'
} else {
    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    $env:OLLAMA_HOST       = '0.0.0.0:11434'
    $env:OLLAMA_KEEP_ALIVE = '30s'
    Start-Process -FilePath $OllamaExe -ArgumentList 'serve' -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $LogDir 'ollama-out.log') `
        -RedirectStandardError  (Join-Path $LogDir 'ollama-err.log')

    $up = $false
    foreach ($i in 1..30) { if (Test-OllamaUp) { $up = $true; break }; Start-Sleep -Seconds 1 }
    if (-not $up) { throw 'Ollama ist nicht hochgekommen - siehe Log in ' + $LogDir }
    Write-Ok 'gestartet'
}

# ------------------------------------------------------------- Container ----
Write-Step 'paperless-ai'
ssh $Server "docker start $Container" 2>&1 | Out-Null
Start-Sleep -Seconds 5
$status = ssh $Server "docker ps --filter name=$Container --format '{{.Status}}'"
if ([string]::IsNullOrWhiteSpace($status)) { throw "Container $Container laeuft nicht" }
Write-Ok "laeuft ($status)"

# -------------------------------------------------------------- Warten ------
Write-Step "Stapellauf laeuft - Ende bei $IdleMinutes Minuten ohne Aktivitaet"
Write-Info 'Abbruch mit Strg+C moeglich, dann .\paperless-ai-batch.ps1 -StopOnly'

$idleChecks   = 0
$maxIdle      = $IdleMinutes
$totalUpdated = 0
$started      = Get-Date

while ($idleChecks -lt $maxIdle) {
    Start-Sleep -Seconds 60
    $count = ssh $Server "docker logs --since 60s $Container 2>&1 | grep -c 'Updated document'"
    $count = [int]($count -replace '\D', '')

    if ($count -gt 0) {
        $idleChecks = 0
        $totalUpdated += $count
        $mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
        Write-Info ("{0,4} Dokumente insgesamt  ({1}/min, laeuft seit {2} min)" -f $totalUpdated, $count, $mins)
    } else {
        $idleChecks++
        Write-Info "keine Aktivitaet ($idleChecks/$maxIdle)"
    }
}

Write-Step 'Fertig'
Write-Ok "$totalUpdated Dokumente verarbeitet in $([math]::Round(((Get-Date) - $started).TotalMinutes,1)) Minuten"

Stop-Everything
