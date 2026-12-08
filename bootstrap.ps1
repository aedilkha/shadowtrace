<#
.SYNOPSIS
  ShadowTrace : installe TOUT le lab sur ce PC (lancé par INSTALL.bat).
.DESCRIPTION
  1. Vérifie le PC (RAM, virtualisation, disque, Hyper-V)
  2. Installe Git, VirtualBox et Vagrant s'ils manquent
  3. Clone (ou met à jour) le repo dans C:\ShadowTrace-lab
  4. Crée et configure les 2 VM avec Vagrant : Wazuh puis Windows 11
  5. Crée les raccourcis sur le bureau
  Relançable sans risque : ce qui est déjà fait est sauté.
  Journal complet : C:\ShadowTrace-lab-install.log
#>
param(
  [string]$DataDrive  = "",          # ex. "D:" ; vide = C: si assez de place, sinon le disque qui a le plus de place
  [string]$InstallDir = "",
  [string]$RepoUrl    = "https://github.com/aedilkha/shadowtrace.git",
  [switch]$SkipChecks
)
$ErrorActionPreference = "Stop"
$ProgressPreference    = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# VirtualBox n'est installé que s'il manque (une version déjà présente, ex. 7.2, est gardée).
# Vagrant : dernière version publiée (la 7.2 de VirtualBox demande Vagrant >= 2.4.8), repli sur 2.4.9.
$VBoxUrl    = "https://download.virtualbox.org/virtualbox/7.1.4/VirtualBox-7.1.4-165100-Win.exe"
$VagrantVer = "2.4.9"
try {
  $vers = (Invoke-RestMethod "https://releases.hashicorp.com/vagrant/index.json" -UseBasicParsing).versions.PSObject.Properties.Name |
          Where-Object { $_ -match '^\d+\.\d+\.\d+$' } | Sort-Object { [version]$_ }
  if ($vers) { $VagrantVer = $vers[-1] }
} catch { }
$VagrantUrl = "https://releases.hashicorp.com/vagrant/$VagrantVer/vagrant_${VagrantVer}_windows_amd64.msi"
$GitUrl     = "https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/Git-2.47.1-64-bit.exe"
$VcRedist   = "https://aka.ms/vs/17/release/vc_redist.x64.exe"

$Log = "C:\ShadowTrace-lab-install.log"
Start-Transcript -Path $Log -Append | Out-Null

function Step($n, $txt) { Write-Host "`n==== [$n/5] $txt ====" -ForegroundColor Cyan }
function Ok($t)   { Write-Host "  OK  $t" -ForegroundColor Green }
function Warn($t) { Write-Host "  !!  $t" -ForegroundColor Yellow }
function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") }
function Download($url, $name) {
  $dst = Join-Path $env:TEMP $name
  if (-not (Test-Path $dst)) { Write-Host "  téléchargement de $name..."; Invoke-WebRequest $url -OutFile $dst -UseBasicParsing }
  return $dst
}

Write-Host @"

   ____  _               _              _____
  / ___|| |__   __ _  __| | _____      _|_   _| __ __ _  ___ ___
  \___ \| '_ \ / _`` |/ _`` |/ _ \ \ /\ / / | || '__/ _`` |/ __/ _ \
   ___) | | | | (_| | (_| | (_) \ V  V /  | || | | (_| | (_|  __/
  |____/|_| |_|\__,_|\__,_|\___/ \_/\_/   |_||_|  \__,_|\___\___|

  Installation automatique du lab (compte 1 à 2 h, surtout des téléchargements).
  Tu peux laisser tourner et revenir plus tard. Journal : $Log

"@ -ForegroundColor Magenta

# ------------------------------------------------------------------ 1. Vérifications
Step 1 "Vérification du PC"
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$cpu   = Get-CimInstance Win32_Processor | Select-Object -First 1
# Choix du disque pour les VM (~80 Go). Les programmes restent sur C:.
$drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object { [pscustomobject]@{ Name = $_.DeviceID; FreeGB = [math]::Round($_.FreeSpace / 1GB) } }
if (-not $DataDrive) {
  $c = $drives | Where-Object Name -eq "C:"
  if ($c.FreeGB -ge 80) { $DataDrive = "C:" } else { $DataDrive = ($drives | Sort-Object FreeGB -Descending | Select-Object -First 1).Name }
}
$DataDrive = $DataDrive.TrimEnd("\")
$freeGB = ($drives | Where-Object Name -eq $DataDrive).FreeGB
if (-not $InstallDir) { $InstallDir = "$DataDrive\ShadowTrace-lab" }
Write-Host "  RAM : $ramGB Go | CPU : $($cpu.Name)"
Write-Host "  Disques : $(($drives | ForEach-Object { "$($_.Name) $($_.FreeGB) Go libres" }) -join ' | ')"
Write-Host "  -> Lab installé sur $DataDrive ($InstallDir)"
if (-not $SkipChecks) {
  if ($ramGB -lt 15) { Warn "Moins de 16 Go de RAM : on réduit les VM à 4 Go."; $env:ST_WIN_RAM = "4096"; $env:ST_WAZUH_RAM = "4096" }
  # Ne compter que ce qui reste à installer
  $needMin = 70; $needIdeal = 90
  if (Test-Path "$DataDrive\ShadowTrace-data\VMs\st-wazuh") { $needMin -= 15; $needIdeal -= 20 }
  if (Test-Path "$DataDrive\ShadowTrace-data\VMs\st-ws-fin-042") { $needMin = 5; $needIdeal = 10 }
  if ($freeGB -lt $needMin) { Warn "Il faut au moins $needMin Go libres sur $DataDrive (idéalement $needIdeal) pour ce qui reste à installer. Libère de la place puis relance."; Stop-Transcript; exit 1 }
  if ($freeGB -lt $needIdeal) { Warn "$freeGB Go libres sur $DataDrive : ça passe, mais c'est juste. Évite d'installer autre chose sur ce disque pendant l'installation." }
  if (-not $cpu.VirtualizationFirmwareEnabled -and -not (Get-CimInstance Win32_ComputerSystem).HypervisorPresent) {
    Warn "La virtualisation est DÉSACTIVÉE dans le BIOS. Redémarre, entre dans le BIOS (Suppr/F2), active 'Intel VT-x' ou 'AMD SVM', puis relance INSTALL.bat."
    Stop-Transcript; exit 1
  }
  if ((Get-CimInstance Win32_ComputerSystem).HypervisorPresent) {
    Warn "Hyper-V (ou WSL2 / sécurité basée sur la virtualisation) est actif : VirtualBox marchera mais beaucoup plus lentement."
    $r = Read-Host "  Désactiver l'hyperviseur Windows (réversible : bcdedit /set hypervisorlaunchtype auto) et redémarrer ? [o/N]"
    if ($r -match '^[oOyY]') {
      bcdedit /set hypervisorlaunchtype off | Out-Null
      Write-Host "  Redémarrage dans 15 s. Après, relance simplement INSTALL.bat." -ForegroundColor Yellow
      Stop-Transcript; shutdown /r /t 15; exit 0
    }
  }
}
Ok "PC compatible"

# ------------------------------------------------------------------ 2. Outils
Step 2 "Installation de Git, VirtualBox et Vagrant"
Refresh-Path
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Start-Process (Download $GitUrl "git-setup.exe") -Wait -ArgumentList "/VERYSILENT /NORESTART /NOCANCEL /SP-"
  Refresh-Path
}
Ok "Git"

$VBoxManage = "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe"
if (-not (Test-Path $VBoxManage)) {
  Start-Process (Download $VcRedist "vc_redist.x64.exe") -Wait -ArgumentList "/install /quiet /norestart"
  Start-Process (Download $VBoxUrl "virtualbox-setup.exe") -Wait -ArgumentList "--silent --ignore-reboot"
}
if (-not (Test-Path $VBoxManage)) { throw "VirtualBox ne s'est pas installé. Installe-le à la main (virtualbox.org) puis relance INSTALL.bat." }
Ok "VirtualBox $(& $VBoxManage --version)"

$Vagrant = "${env:ProgramFiles}\Vagrant\bin\vagrant.exe"
if (-not (Test-Path $Vagrant)) {
  Start-Process msiexec.exe -Wait -ArgumentList "/i `"$(Download $VagrantUrl 'vagrant.msi')`" /qn /norestart"
  Refresh-Path
}
if (-not (Test-Path $Vagrant)) { $Vagrant = (Get-Command vagrant -ErrorAction SilentlyContinue).Source }
if (-not $Vagrant) { throw "Vagrant introuvable après installation. Redémarre le PC puis relance INSTALL.bat." }
Ok "Vagrant $((& $Vagrant --version) -join ' ')"

# ------------------------------------------------------------------ 3. Repo
Step 3 "Récupération du projet ShadowTrace"
$ErrorActionPreference = "Continue"     # git écrit sa progression sur stderr
if (Test-Path "$InstallDir\.git") { git -C $InstallDir pull --ff-only } else { git clone $RepoUrl $InstallDir }
$ErrorActionPreference = "Stop"
if (-not (Test-Path "$InstallDir\Vagrantfile")) { throw "Le clonage du repo a échoué (connexion Internet ?)." }
Ok "Projet dans $InstallDir"

# ------------------------------------------------------------------ 4. VM
Step 4 "Création des VM (la VM Windows est grosse : ~20 Go à télécharger la première fois)"
# Images Vagrant et disques des VM sur le disque choisi (pas sur C: si on a choisi un autre disque)
$env:VAGRANT_HOME = "$DataDrive\ShadowTrace-data\vagrant.d"
[Environment]::SetEnvironmentVariable("VAGRANT_HOME", $env:VAGRANT_HOME, "User")
New-Item -ItemType Directory -Force -Path $env:VAGRANT_HOME, "$DataDrive\ShadowTrace-data\VMs" | Out-Null
$env:ST_VM_FOLDER = "$DataDrive\ShadowTrace-data\VMs"
Ok "Images Vagrant : $env:VAGRANT_HOME | Disques des VM : $env:ST_VM_FOLDER"
# VirtualBox ne supporte pas deux services VBoxSVC (un normal + un admin) en même temps : E_ACCESSDENIED.
# On ferme toute instance déjà ouverte pour que tout passe par le même service (celui de ce script admin).
# Mais d'abord on éteint PROPREMENT les VM du lab déjà allumées (couper VBoxSVC les tuerait net).
$running = (& $VBoxManage list runningvms 2>$null) | ForEach-Object { if ($_ -match '^"(st-[^"]+)"') { $Matches[1] } }
foreach ($vm in $running) {
  Write-Host "  arrêt propre de $vm..."
  & $VBoxManage controlvm $vm acpipowerbutton 2>$null | Out-Null
}
for ($i = 0; $i -lt 36 -and $running; $i++) {
  Start-Sleep 5
  $still = (& $VBoxManage list runningvms 2>$null) -match '"st-'
  if (-not $still) { break }
}
if ((& $VBoxManage list runningvms 2>$null) -match '"st-') {
  Warn "Une VM du lab ne s'est pas éteinte. Ferme-la depuis VirtualBox (Fichier > Fermer > Envoyer le signal d'extinction) puis relance INSTALL.bat."
  Stop-Transcript; exit 1
}
Get-Process VirtualBox, VirtualBoxVM, VBoxSVC, VBoxSDS -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep 3
Push-Location $InstallDir
$ErrorActionPreference = "Continue"     # Vagrant écrit des infos sur stderr
foreach ($vm in "wazuh", "win") {
  Write-Host "`n  --> vagrant up $vm" -ForegroundColor Cyan
  & $Vagrant up $vm --provider virtualbox
  if ($LASTEXITCODE -ne 0) {
    Warn "La VM '$vm' a rencontré une erreur. Envoie la fin du journal $Log à Claude."
    Warn "Tu peux aussi relancer INSTALL.bat : ce qui est déjà fait sera sauté."
    Pop-Location; Stop-Transcript; exit 1
  }
}
$ErrorActionPreference = "Stop"
Pop-Location
Ok "VM wazuh + WS-FIN-042 prêtes"

# ------------------------------------------------------------------ 5. Raccourcis
Step 5 "Raccourcis sur le bureau"
$desk = [Environment]::GetFolderPath("Desktop")
Set-Content "$desk\ShadowTrace - Dashboard Wazuh.url" "[InternetShortcut]`r`nURL=https://localhost:8443"
Set-Content "$desk\ShadowTrace - Demarrer le lab.bat"  "@echo off`r`nset VAGRANT_HOME=$env:VAGRANT_HOME`r`nset ST_VM_FOLDER=$env:ST_VM_FOLDER`r`ncd /d $InstallDir`r`nvagrant up`r`nstart https://localhost:8443`r`npause"
Set-Content "$desk\ShadowTrace - Arreter le lab.bat"   "@echo off`r`nset VAGRANT_HOME=$env:VAGRANT_HOME`r`ncd /d $InstallDir`r`nvagrant halt`r`npause"
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut("$desk\ShadowTrace - Projet.lnk"); $lnk.TargetPath = $InstallDir; $lnk.Save()
Ok "4 raccourcis créés"

Write-Host @"

=====================================================================
  LE LAB EST PRÊT
  Dashboard Wazuh : https://localhost:8443   (admin / SecretPassword)
                    -> accepte l'avertissement de certificat (normal en lab)
  VM Windows      : fenêtre VirtualBox 'st-ws-fin-042' (vagrant / vagrant)
  Scénario        : $InstallDir\scenario\RUNBOOK.md
  Arrêter le lab  : raccourci 'ShadowTrace - Arreter le lab' sur le bureau
=====================================================================
"@ -ForegroundColor Green
Start-Process "https://localhost:8443"
Stop-Transcript | Out-Null
