# ShadowTrace

**Détecter le Shadow AI et enquêter sur un agent IA détourné, de bout en bout, dans un lab SOC reproductible.**

> Projet portfolio Blue Team / Purple Team (DFIR · Détection · Sécurité de l'IA).
> Tout le lab est versionné ici (« lab as code ») : on clone, on lance les scripts, on rejoue l'attaque, on enquête.

---

## Le pitch en 30 secondes

Dans une entreprise, un comptable utilise des IA non autorisées (ChatGPT, Gemini) à côté de l'IA approuvée (Claude).
Il fait aussi tourner un petit **agent IA local** (Python + Ollama) qui résume automatiquement les factures reçues.
Un attaquant envoie une **facture piégée** : du texte invisible dans le PDF contient une **injection de prompt**.
L'agent obéit, lit le fichier clients et l'**exfiltre** vers un serveur externe.

ShadowTrace montre comment un SOC :

1. **voit** le Shadow AI et l'agent sur le poste (Sysmon) ;
2. **détecte** l'attaque avec des règles Wazuh écrites pour ce scénario ;
3. **enquête** (timeline, artefacts, IOC) et **mappe** l'incident sur MITRE ATT&CK et MITRE ATLAS ;
4. **rédige** un rapport d'incident (NIST SP 800-61) ;
5. **rejoue** l'incident dans une carte 3D interactive alimentée par les vraies alertes.

## Architecture

```mermaid
flowchart LR
  subgraph HOST["PC de bureau (16 Go RAM) · VirtualBox + Vagrant"]
    subgraph WIN["VM Windows 11 · WS-FIN-042 · 10.10.10.20"]
      U[Utilisateur] --> B[Navigateur]
      U --> AG[invoice_agent.py]
      AG --> OL[Ollama · modèle local]
      AG --> PDF[Facture piégée.pdf]
      AG --> CSV[clients_2026.csv]
      SY[Sysmon + config SwiftOnSecurity] --> WA[Agent Wazuh]
      AGLOG[agent.jsonl] --> WA
    end
    subgraph LNX["VM Ubuntu Server · wazuh · 10.10.10.10"]
      WM[Wazuh Manager + règles ShadowTrace]
      WI[Wazuh Indexer]
      WD[Wazuh Dashboard]
      SINK[exfil_sink.py · « attaquant » :8080]
    end
  end
  B -- Shadow AI --> NET((Internet: chatgpt.com, gemini, claude.ai))
  AG -- exfiltration HTTP POST --> SINK
  WA -- 1514/1515 --> WM --> WI --> WD
```

| Composant | Rôle | RAM |
|---|---|---|
| VM Ubuntu Server 24.04 | Wazuh 4.x en Docker *single-node* + serveur « attaquant » du labo | 5 Go |
| VM Windows 11 Enterprise (éval. 90 j) | Poste victime : Sysmon, agent Wazuh, Ollama, agent IA Python | 5 Go |
| Hôte (ton PC) | VirtualBox + navigateur pour le dashboard | ~6 Go restants |

Détails : [docs/architecture.md](docs/architecture.md).

> **Sécurité du lab :** l'exfiltration part vers une VM du labo (`exfil-relay.lab`), jamais vers Internet. Les données clients sont **100 % factices** (générées par script).

## Installation en un double-clic (PC Windows, 16 Go de RAM)

1. Télécharge **[le projet en ZIP](https://github.com/aedilkha/shadowtrace/archive/refs/heads/main.zip)** et extrais-le (clic droit > « Extraire tout »).
2. Double-clique sur **`INSTALL.bat`**, accepte la demande administrateur (et l'avertissement SmartScreen : « Informations complémentaires » > « Exécuter quand même »).

   Alternative sans ZIP : PowerShell **en administrateur**, puis
   `irm https://raw.githubusercontent.com/aedilkha/shadowtrace/main/bootstrap.ps1 -OutFile $env:TEMP\st.ps1; powershell -ExecutionPolicy Bypass -File $env:TEMP\st.ps1`
3. Laisse tourner (1 à 2 h la première fois, surtout des téléchargements). À la fin, le dashboard Wazuh s'ouvre tout seul.

Ce que fait `INSTALL.bat` ([bootstrap.ps1](bootstrap.ps1)) :

| | Étape | Détail |
|---|---|---|
| 1 | Vérifie le PC | RAM, virtualisation BIOS, Hyper-V, choisit le disque (C: ou un autre) qui a ~80 Go libres |
| 2 | Installe les outils | Git, VirtualBox 7.1, Vagrant 2.4 (versions compatibles entre elles) |
| 3 | Clone le repo | dans `C:\ShadowTrace-lab` (ou le met à jour) |
| 4 | Crée les 2 VM ([Vagrantfile](Vagrantfile)) | **wazuh** : Ubuntu + Wazuh Docker + règles ShadowTrace + serveur « attaquant ». **WS-FIN-042** : Windows 11 + Sysmon + agent Wazuh + Python + Ollama + données factices |
| 5 | Raccourcis bureau | Dashboard, Démarrer le lab, Arrêter le lab, Projet |

Relançable sans risque : en cas d'erreur, relance `INSTALL.bat`, ce qui est déjà fait est sauté. Journal : `C:\ShadowTrace-lab-install.log`.

| Après l'installation | |
|---|---|
| Dashboard Wazuh | https://localhost:8443 (`admin` / `SecretPassword`) |
| VM Windows | fenêtre VirtualBox `st-ws-fin-042` (`vagrant` / `vagrant`) |
| Rejouer l'attaque | [scenario/RUNBOOK.md](scenario/RUNBOOK.md) |
| Rapport | [reports/incident-report-template.md](reports/incident-report-template.md) |
| Rejeu 3D | `python tools/wazuh_to_3d.py` puis `viz/shadowtrace-3d.html` |

Installation manuelle, étape par étape (pour comprendre ce que fait l'automatisation) : [docs/01-host-setup.md](docs/01-host-setup.md) puis [docs/02-lab-build.md](docs/02-lab-build.md).

## Détections

| ID | Ce qui est détecté | Source | Niveau | Mapping |
|---|---|---|---|---|
| 100100 | Requête DNS vers une IA générative **non approuvée** | Sysmon 22 | 8 | ATT&CK T1567 · Shadow AI |
| 100101 | IA **approuvée** (Claude) : journalisée, pas d'alerte | Sysmon 22 | 3 | Liste blanche (anti faux positif) |
| 100110 | Démarrage d'un runtime LLM local (Ollama) | Sysmon 1 | 5 | ATLAS AML.T0040 (contexte) |
| 100111 | Process Python qui parle au LLM local (port 11434) | Sysmon 3 | 6 | Agent IA actif |
| 100120 | PDF déposé dans Downloads | Sysmon 11 | 5 | ATT&CK T1566.001 |
| 100121 | **Injection de prompt** dans une sortie d'outil de l'agent | Log agent JSON | 12 | ATLAS AML.T0051.001 |
| 100122 | L'agent lit un fichier sensible (Finance/clients) | Log agent JSON | 10 | ATLAS AML.T0053 · ATT&CK T1005 |
| 100130 | Python résout un domaine hors liste blanche | Sysmon 22 | 10 | ATT&CK T1071.001 |
| 100131 | Python : connexion sortante vers une IP non locale | Sysmon 3 | 10 | ATT&CK T1041 |
| 100140 | **Corrélation** : injection + exfiltration en < 5 min | Corrélation | 15 | ATLAS AML.T0086 · ATT&CK T1567 |

Règles : [rules/shadowtrace_rules.xml](rules/shadowtrace_rules.xml) · Mapping complet : [docs/mitre-mapping.md](docs/mitre-mapping.md).

## Structure du repo

```
shadowtrace/
├── docs/                  # architecture, installation, plan, mapping MITRE
├── INSTALL.bat           # installation en un double-clic
├── bootstrap.ps1         # ce que lance INSTALL.bat
├── Vagrantfile           # définition des 2 VM
├── infra/
│   ├── vagrant/           # provisioning automatique des VM
│   ├── virtualbox/        # réseau du lab (PowerShell, sur l'hôte)
│   ├── wazuh/             # install Wazuh Docker + déploiement des règles (VM Ubuntu)
│   └── windows/           # Sysmon, agent Wazuh, préparation du scénario (VM Windows)
├── config/
│   ├── sysmon/            # ajouts ShadowTrace à la config SwiftOnSecurity
│   └── wazuh-agent/       # blocs ossec.conf (Sysmon + log de l'agent IA)
├── rules/                 # règles de détection Wazuh custom
├── scenario/
│   ├── agent/             # agent IA vulnérable (Python + Ollama)
│   ├── payloads/          # génération facture piégée + données factices
│   ├── attacker/          # serveur d'exfiltration du labo
│   ├── shadow-ai/         # génération du trafic Shadow AI
│   └── RUNBOOK.md         # rejeu de l'attaque pas à pas
├── tools/                 # export alertes Wazuh -> JSON pour la carte 3D
├── viz/                   # carte 3D interactive de l'incident
├── evidence/              # artefacts collectés (ignorés par git sauf README)
└── reports/               # modèle + rapport d'incident final
```

## Plan

Voir [docs/00-plan.md](docs/00-plan.md).

## Compétences démontrées

Ingénierie de détection (Sysmon, Wazuh, règles XML, corrélation) · Investigation endpoint Windows · Sécurité des agents IA (prompt injection indirecte, abus d'outils) · MITRE ATT&CK & ATLAS · Réponse à incident NIST 800-61 · Infrastructure as code · Visualisation d'incident.

## Avertissement

Projet pédagogique, à exécuter uniquement dans un lab isolé. Aucune donnée réelle, aucun domaine externe ciblé.
