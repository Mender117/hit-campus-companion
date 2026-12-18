$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$python = Join-Path $projectRoot '.venv\Scripts\python.exe'
$localDir = Join-Path $projectRoot 'target\local'
$settingsFile = Join-Path $projectRoot '.env'

if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    throw "The project Python environment was not found at $python"
}
if (-not (Test-Path -LiteralPath $settingsFile -PathType Leaf)) {
    throw "The local configuration was not found at $settingsFile"
}

function Test-Ollama {
    try {
        $null = Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/version' -TimeoutSec 2
        return $true
    }
    catch {
        return $false
    }
}

$usesLocalModel = if ($env:AI_PROVIDER) {
    $env:AI_PROVIDER -eq 'ollama'
} else {
    Select-String -LiteralPath $settingsFile -Pattern '^AI_PROVIDER\s*=\s*ollama\s*$' -Quiet
}

if ($usesLocalModel -and -not (Test-Ollama)) {
    $ollama = Join-Path $localDir 'ollama\ollama.exe'
    if (-not (Test-Path -LiteralPath $ollama -PathType Leaf)) {
        throw "The local Ollama executable was not found at $ollama"
    }

    $env:OLLAMA_MODELS = Join-Path $localDir 'ollama-models'
    $env:OLLAMA_HOST = '127.0.0.1:11434'
    $env:OLLAMA_NO_CLOUD = '1'
    $serverLog = Join-Path $localDir 'ollama.err.log'
    $server = Start-Process -FilePath $ollama -ArgumentList 'serve' -WorkingDirectory $localDir `
        -WindowStyle Hidden -RedirectStandardOutput (Join-Path $localDir 'ollama.out.log') `
        -RedirectStandardError $serverLog -PassThru
    $until = (Get-Date).AddSeconds(30)
    while (-not (Test-Ollama)) {
        if ($server.HasExited -or (Get-Date) -ge $until) {
            throw "Ollama did not become ready. See $serverLog"
        }
        Start-Sleep -Milliseconds 500
    }
}

Push-Location -LiteralPath $projectRoot
try {
    & $python -m uvicorn app.main:app --host 127.0.0.1 --port 8080
    exit $LASTEXITCODE
}
finally {
    Pop-Location
}
