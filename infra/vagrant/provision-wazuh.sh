#!/usr/bin/env bash
# Provisioning automatique de la VM st-wazuh (appelé par Vagrant, le repo est monté dans /vagrant).
set -euo pipefail
REPO=/vagrant

# Après un arrêt brutal, GRUB attend une touche indéfiniment : on force un démarrage automatique.
if ! grep -q '^GRUB_RECORDFAIL_TIMEOUT=' /etc/default/grub; then
  echo 'GRUB_RECORDFAIL_TIMEOUT=5' >> /etc/default/grub
  sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=2/' /etc/default/grub
  update-grub || true
fi

echo "=== [ShadowTrace] 1/4 Installation de Wazuh ==="
bash "$REPO/infra/wazuh/install-wazuh-docker.sh"

echo "=== [ShadowTrace] 2/4 Attente de l'API du manager ==="
for i in $(seq 1 60); do
  code=$(curl -sk -o /dev/null -w '%{http_code}' -u 'wazuh-wui:MyS3cr37P450r.*-' -X POST \
         'https://localhost:55000/security/user/authenticate?raw=true' || true)
  [[ "$code" == "200" ]] && break
  sleep 10
done

echo "=== [ShadowTrace] 3/4 Règles de détection ShadowTrace ==="
bash "$REPO/infra/wazuh/deploy-rules.sh"
sleep 20
bash "$REPO/infra/wazuh/test-rules.sh" || echo "!! Certains tests de règles échouent : à corriger ensemble, le lab reste utilisable."

echo "=== [ShadowTrace] 4/4 Serveur « attaquant » du lab (exfil-relay.lab:8080) ==="
mkdir -p /var/lib/shadowtrace/exfil
cat > /etc/systemd/system/shadowtrace-exfil-sink.service <<EOF
[Unit]
Description=ShadowTrace lab exfiltration sink (exfil-relay.lab:8080)
After=network-online.target

[Service]
ExecStart=/usr/bin/python3 $REPO/scenario/attacker/exfil_sink.py --port 8080 --out /var/lib/shadowtrace/exfil
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now shadowtrace-exfil-sink.service
echo "Exfiltrations reçues : /var/lib/shadowtrace/exfil (journalctl -u shadowtrace-exfil-sink -f)"
echo "=== [ShadowTrace] VM wazuh prête : dashboard https://localhost:8443 (admin / SecretPassword) ==="
