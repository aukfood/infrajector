#!/usr/bin/env bash
# Image de base des injecteurs Playwright (Debian 13).
# Lancé par Packer en root (sudo) sur la VM de construction. Aucun élément propre
# à Proxmox : le même script sert aussi à packer/ovh et au constructeur QEMU (image neutre).
#
# Variables (fournies par Packer, voir */variables.pkr.hcl) :
#   NODEJS_MAJOR              version majeure de Node.js (NodeSource), ex. 22
#   NODESOURCE_FINGERPRINT       empreinte attendue de la clé NodeSource
#   PLAYWRIGHT_VERSION         version utilisée pour « install-deps » (paquets système seuls)
#   INSTALL_PLAYWRIGHT_DEPS  true/false
#   INSTALL_NETBIRD          true/false : agent NetBird (non inscrit, service désactivé)
#   NETBIRD_FINGERPRINT      empreinte attendue de la clé du dépôt APT NetBird
#
# Contenu : mises à jour, qemu-guest-agent, Node.js NodeSource (dépôt deb822 + préférence
# 600, comme ansible/tasks/prerequisites.yml), dépendances système de Chromium, agent
# NetBird (optionnel, jamais inscrit dans l'image), puis nettoyage pour que chaque clone soit une nouvelle machine (cloud-init, machine-id,
# clés d'hôte SSH). Les navigateurs Playwright eux-mêmes restent installés par Ansible :
# ils vont dans le $HOME de l'utilisateur de campagne (créé au clonage) et dépendent de
# la version de playwright du projet.
set -euo pipefail

: "${NODEJS_MAJOR:=22}"
: "${NODESOURCE_FINGERPRINT:?NodeSource fingerprint missing}"
: "${PLAYWRIGHT_VERSION:=}"
: "${INSTALL_PLAYWRIGHT_DEPS:=true}"
: "${INSTALL_NETBIRD:=true}"
: "${NETBIRD_FINGERPRINT:=}"
export DEBIAN_FRONTEND=noninteractive
# Attendre (10 min max) la fin d'unattended-upgrades, lancé tout seul au premier démarrage.
APT_OPTS=(-y -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

step() { printf '\n==> %s\n' "$*"; }

step "Waiting for cloud-init to finish (first boot)"
cloud-init status --wait >/dev/null || true

step "Debian updates"
apt-get update
apt-get "${APT_OPTS[@]}" full-upgrade
apt-get "${APT_OPTS[@]}" install --no-install-recommends \
  qemu-guest-agent ca-certificates curl gnupg git rsync util-linux systemd-timesyncd
systemctl enable qemu-guest-agent >/dev/null 2>&1 || true
# Démarré tout de suite (l'image Debian officielle ne l'a pas) : Proxmox s'en sert pour
# l'arrêt propre de la VM de construction en fin de build.
systemctl start qemu-guest-agent >/dev/null 2>&1 || true
systemctl enable systemd-timesyncd >/dev/null 2>&1 || true

step "Node.js ${NODEJS_MAJOR} from NodeSource (deb822)"
# Le nodejs de NodeSource contient npm et entre en conflit avec le npm de Debian.
apt-get "${APT_OPTS[@]}" purge npm >/dev/null 2>&1 || true
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key -o /etc/apt/keyrings/nodesource.asc.tmp
expected="$(echo "${NODESOURCE_FINGERPRINT}" | tr -d ' ' | tr '[:lower:]' '[:upper:]')"
if ! gpg --show-keys --with-colons /etc/apt/keyrings/nodesource.asc.tmp | grep -q "^fpr:::::::::${expected}:"; then
  echo "ERROR: unexpected NodeSource key fingerprint" >&2
  rm -f /etc/apt/keyrings/nodesource.asc.tmp
  exit 1
fi
mv /etc/apt/keyrings/nodesource.asc.tmp /etc/apt/keyrings/nodesource.asc
chmod 0644 /etc/apt/keyrings/nodesource.asc
case "$(dpkg --print-architecture)" in arm64) arch=arm64 ;; *) arch=amd64 ;; esac
cat > /etc/apt/sources.list.d/nodesource.sources <<SOURCES
# Image infrajector (Packer) ; Ansible gère le même fichier ensuite.
Types: deb
URIs: https://deb.nodesource.com/node_${NODEJS_MAJOR}.x
Suites: nodistro
Components: main
Architectures: ${arch}
Signed-By: /etc/apt/keyrings/nodesource.asc
SOURCES
cat > /etc/apt/preferences.d/nodesource <<'PREF'
Package: nodejs
Pin: origin deb.nodesource.com
Pin-Priority: 600
PREF
apt-get update
apt-get "${APT_OPTS[@]}" install nodejs
major="$(node -p "process.versions.node.split('.')[0]")"
if [ "${major}" != "${NODEJS_MAJOR}" ]; then
  echo "ERROR: Node.js ${major} installed, ${NODEJS_MAJOR} expected" >&2
  exit 1
fi
echo "node $(node --version), npm $(npm --version)"

if [ "${INSTALL_PLAYWRIGHT_DEPS}" = "true" ] && [ -n "${PLAYWRIGHT_VERSION}" ]; then
  step "Chromium system dependencies (playwright@${PLAYWRIGHT_VERSION} install-deps)"
  # Paquets APT seulement (polices, bibliothèques) : aucun navigateur n'est téléchargé.
  # Ansible relance « install-deps » avec la version du projet ; il ne fera que compléter.
  tmp="$(mktemp -d)"
  (cd "${tmp}" && NPM_CONFIG_UPDATE_NOTIFIER=false npx -y "playwright@${PLAYWRIGHT_VERSION}" install-deps chromium)
  rm -rf "${tmp}" /root/.npm
else
  step "Chromium dependencies not installed (left to Ansible)"
fi

if [ "${INSTALL_NETBIRD}" = "true" ]; then
  step "NetBird agent (official APT repository, not enrolled)"
  : "${NETBIRD_FINGERPRINT:?NetBird fingerprint missing}"
  curl -fsSL https://pkgs.netbird.io/debian/public.key -o /etc/apt/keyrings/netbird.asc.tmp
  expected="$(echo "${NETBIRD_FINGERPRINT}" | tr -d ' ' | tr '[:lower:]' '[:upper:]')"
  if ! gpg --show-keys --with-colons /etc/apt/keyrings/netbird.asc.tmp | grep -q "^fpr:::::::::${expected}:"; then
    echo "ERROR: unexpected NetBird key fingerprint" >&2
    rm -f /etc/apt/keyrings/netbird.asc.tmp
    exit 1
  fi
  mv /etc/apt/keyrings/netbird.asc.tmp /etc/apt/keyrings/netbird.asc
  chmod 0644 /etc/apt/keyrings/netbird.asc
  cat > /etc/apt/sources.list.d/netbird.sources <<'SOURCES'
# Image infrajector (Packer) : agent NetBird, inscrit par Ansible (netbird_enabled=true).
Types: deb
URIs: https://pkgs.netbird.io/debian
Suites: stable
Components: main
Signed-By: /etc/apt/keyrings/netbird.asc
SOURCES
  apt-get update
  apt-get "${APT_OPTS[@]}" install netbird
  # Le paquet démarre le service : l'arrêter et le désactiver. Ansible le démarre
  # seulement si netbird_enabled=true (aucune connexion sortante sinon).
  systemctl disable --now netbird >/dev/null 2>&1 || true
  netbird version
else
  step "NetBird agent not installed (install_netbird = false)"
fi

step "Cleanup for the template"
apt-get "${APT_OPTS[@]}" autoremove --purge
apt-get clean
rm -rf /var/lib/apt/lists/*
# Nouvelle instance cloud-init à chaque clone (utilisateur, clé, réseau, clés d'hôte).
cloud-init clean --logs
# Règle sudo (/etc/sudoers.d/90-cloud-init-users) volontairement conservée :
# Packer en a besoin juste après ce script pour retirer sa clé temporaire, et
# cloud-init réécrit ce fichier pour l'utilisateur de campagne à chaque clone.
# Clés d'hôte SSH : régénérées par cloud-init au premier démarrage du clone.
rm -f /etc/ssh/ssh_host_*
# NetBird : aucune identité dans l'image (clé WireGuard et pair créés à l'inscription
# de chaque clone par Ansible).
rm -f /etc/netbird/config.json
rm -rf /var/lib/netbird
# machine-id vide : systemd en génère un nouveau au démarrage (DHCP, journaux distincts).
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -s /etc/machine-id /var/lib/dbus/machine-id 2>/dev/null || true
journalctl --rotate >/dev/null 2>&1 || true
journalctl --vacuum-time=1s >/dev/null 2>&1 || true
df -h / | tail -1
sync
step "Image ready"
