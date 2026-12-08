# -*- mode: ruby -*-
# ShadowTrace : le lab complet en une commande (`vagrant up`), lancée automatiquement par INSTALL.bat.
#
#   st-wazuh       Ubuntu 24.04  10.10.10.10  Wazuh (Docker single-node) + règles ShadowTrace + serveur « attaquant »
#   st-ws-fin-042  Windows 11    10.10.10.20  Sysmon + agent Wazuh + Python + Ollama + scénario
#
# Budget RAM pour un PC de 16 Go : 5 Go + 5 Go, il reste ~6 Go à l'hôte.
# Pour réduire : $env:ST_WIN_RAM=4096 avant `vagrant up`.

WAZUH_RAM = (ENV["ST_WAZUH_RAM"] || 5120).to_i
WIN_RAM   = (ENV["ST_WIN_RAM"]   || 5120).to_i
VM_FOLDER = ENV["ST_VM_FOLDER"]   # ex. D:\ShadowTrace-data\VMs (fixé par bootstrap.ps1)

Vagrant.configure("2") do |config|
  config.vm.box_check_update = false

  # Place les disques des VM dans VM_FOLDER sans changer le dossier par défaut de VirtualBox
  if VM_FOLDER
    config.trigger.before :up do |t|
      t.ruby do |env, machine|
        next if machine.id
        vbm = Vagrant::Util::Platform.windows? ? File.join(ENV["ProgramFiles"] || "C:/Program Files", "Oracle", "VirtualBox", "VBoxManage.exe") : "VBoxManage"
        $st_old_folder ||= `"#{vbm}" list systemproperties`[/Default machine folder:\s*(.+)$/, 1].to_s.strip
        system(%Q("#{vbm}" setproperty machinefolder "#{VM_FOLDER}"))
      end
    end
    config.trigger.after :up do |t|
      t.ruby do |env, machine|
        vbm = Vagrant::Util::Platform.windows? ? File.join(ENV["ProgramFiles"] || "C:/Program Files", "Oracle", "VirtualBox", "VBoxManage.exe") : "VBoxManage"
        system(%Q("#{vbm}" setproperty machinefolder "#{$st_old_folder}")) if $st_old_folder && !$st_old_folder.empty?
      end
    end
  end

  # ---------------------------------------------------------------- SIEM
  config.vm.define "wazuh", primary: true do |w|
    w.vm.box      = "bento/ubuntu-24.04"
    w.vm.hostname = "wazuh"
    w.vm.network "private_network", ip: "10.10.10.10"
    w.vm.network "forwarded_port", guest: 443,   host: 8443,  id: "dashboard"
    w.vm.network "forwarded_port", guest: 55000, host: 55000, id: "wazuh-api"
    w.vm.network "forwarded_port", guest: 9200,  host: 9200,  id: "indexer"
    w.vm.provider "virtualbox" do |vb|
      vb.name   = "st-wazuh"
      vb.memory = WAZUH_RAM
      vb.cpus   = 2
    end
    w.vm.provision "shell", path: "infra/vagrant/provision-wazuh.sh"
  end

  # ---------------------------------------------------------------- Poste victime
  config.vm.define "win" do |v|
    v.vm.box          = "gusztavvargadr/windows-11"
    v.vm.hostname     = "WS-FIN-042"
    v.vm.guest        = :windows
    v.vm.communicator = "winrm"
    v.vm.boot_timeout = 1200
    v.winrm.timeout   = 1800
    v.vm.network "private_network", ip: "10.10.10.20"
    v.vm.provider "virtualbox" do |vb|
      vb.name   = "st-ws-fin-042"
      vb.memory = WIN_RAM
      vb.cpus   = 2
      vb.gui    = true            # tu vois le bureau Windows s'ouvrir
      vb.customize ["modifyvm", :id, "--clipboard-mode", "bidirectional"]
    end
    v.vm.provision "shell", path: "infra/vagrant/provision-windows.ps1", privileged: true
  end
end
