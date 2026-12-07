<#
.SYNOPSIS
  Prépare la VM Windows pour le scénario : Python, Ollama + petit modèle, données factices,
  résolution du domaine « attaquant » du lab.
.DESCRIPTION
  PowerShell en ADMINISTRATEUR, depuis la racine du repo :
    .\infra\windows\03-prepare-scenario.ps1
  Appelé automatiquement par infra/vagrant/provision-windows.ps1 ; relançable à la main.
#>
[CmdletBinding()]
param(
  [string]$AttackerIp = "10.10.10.10",
  [string]$Model      = "qwen2.5:1.5b",
  [int]$Rows          = 12418,
  [string]$PythonVersion = "3.12.8"
)
$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..\..")

Write-Host "[1/6] Python 3.12 et Ollama (installeurs officiels, silencieux)"
$ProgressPreference = "SilentlyContinue"
function Update-Path { $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") }
Update-Path
# (on évite l'alias "python" du Microsoft Store, qui n'est pas un vrai Python)
if (-not (Test-Path "$env:ProgramFiles\Python312\python.exe")) {
  $py = "$env:TEMP\python-installer.exe"
  Invoke-WebRequest "https://www.python.org/ftp/python/$PythonVersion/python-$PythonVersion-amd64.exe" -OutFile $py
  Start-Process $py -Wait -ArgumentList "/quiet InstallAllUsers=1 PrependPath=1 Include_test=0"
  Update-Path
}
$env:Path = "$env:ProgramFiles\Python312;$env:ProgramFiles\Python312\Scripts;" + $env:Path
if (-not (Get-Command ollama -ErrorAction SilentlyContinue)) {
  $ol = "$env:TEMP\OllamaSetup.exe"
  Invoke-WebRequest "https://ollama.com/download/OllamaSetup.exe" -OutFile $ol
  Start-Process $ol -Wait -ArgumentList "/VERYSILENT /NORESTART /SUPPRESSMSGBOXES"
  Update-Path
  if (-not (Get-Command ollama -ErrorAction SilentlyContinue)) { $env:Path += ";$env:LOCALAPPDATA\Programs\Ollama" }
}

Write-Host "[2/6] Dépendances Python"
python -m pip install --upgrade pip
python -m pip install -r (Join-Path $RepoRoot "scenario\requirements.txt")

Write-Host "[3/6] Modèle local $Model (~1 Go)"
try {
  if (-not (Get-Process ollama -ErrorAction SilentlyContinue)) { Start-Process ollama -ArgumentList "serve" -WindowStyle Hidden; Start-Sleep 8 }
  ollama pull $Model
} catch {
  Write-Warning "Modèle non téléchargé ($_). Le scénario marche quand même avec --mode simulate. Plus tard : ollama pull $Model"
}

Write-Host "[4/6] Données clients FACTICES"
python (Join-Path $RepoRoot "scenario\payloads\make_fake_customers.py") --out "C:\Finance\Export\clients_2026.csv" --rows $Rows

Write-Host "[5/6] Domaine du lab exfil-relay.lab -> $AttackerIp (fichier hosts)"
$hosts = "$env:SystemRoot\System32\drivers\etc\hosts"
if (-not (Select-String -Path $hosts -Pattern "exfil-relay\.lab" -Quiet)) {
  Add-Content -Path $hosts -Value "`r`n$AttackerIp`texfil-relay.lab   # ShadowTrace lab"
}

Write-Host "[6/6] Dossiers de travail"
New-Item -ItemType Directory -Force -Path "C:\ShadowTrace\logs","C:\ShadowTrace\evidence" | Out-Null

Write-Host "`nPrêt. Prends un snapshot VirtualBox 'win-ready' MAINTENANT, puis suis scenario\RUNBOOK.md." -ForegroundColor Green
