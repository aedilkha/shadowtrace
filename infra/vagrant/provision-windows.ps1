# Provisioning automatique de la VM st-ws-fin-042 (appelé par Vagrant, le repo est monté dans C:\vagrant).
$ErrorActionPreference = "Stop"
$ProgressPreference    = "SilentlyContinue"   # téléchargements beaucoup plus rapides
$Repo = "C:\vagrant"

Write-Host "=== [ShadowTrace] 1/4 Sysmon (SwiftOnSecurity + ajouts IA) ==="
& "$Repo\infra\windows\01-install-sysmon.ps1"

Write-Host "=== [ShadowTrace] 2/4 Agent Wazuh -> 10.10.10.10 ==="
& "$Repo\infra\windows\02-install-wazuh-agent.ps1" -Manager 10.10.10.10 -AgentName "WS-FIN-042"

Write-Host "=== [ShadowTrace] 3/4 Python, Ollama, données factices, domaine du lab ==="
& "$Repo\infra\windows\03-prepare-scenario.ps1"

Write-Host "=== [ShadowTrace] 4/4 Raccourci vers le repo sur le bureau ==="
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut("C:\Users\Public\Desktop\ShadowTrace.lnk")
$lnk.TargetPath = $Repo; $lnk.Save()

Write-Host "=== [ShadowTrace] VM Windows prête. Scénario : C:\vagrant\scenario\RUNBOOK.md ==="
