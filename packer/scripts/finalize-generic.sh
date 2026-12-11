#!/usr/bin/env bash
# Complément de provision.sh pour une image qcow2 générique (constructeur QEMU).
# provision.sh a déjà fait : apt clean, cloud-init clean --logs, clés d'hôte SSH,
# machine-id tronqué. Ici : passage en image vraiment générique avant extinction :
# cloud-init clean --logs --machine-id, retrait de la clé (et de l'utilisateur de
# construction s'il n'est pas debian), nouveau passage apt clean.
# L'utilisateur debian est conservé (comme l'image officielle) : OpenTofu / cloud-init
# le renomment en username au déploiement ; Packer a encore besoin de sudo pour
# ssh_clear_authorized_keys et l'extinction.
set -euo pipefail

: "${BUILD_USER:=debian}"
export DEBIAN_FRONTEND=noninteractive

step() { printf '\n==> %s\n' "$*"; }

step "Generic image cleanup"
cloud-init clean --logs --machine-id || cloud-init clean --logs || true
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -s /etc/machine-id /var/lib/dbus/machine-id 2>/dev/null || true
rm -f /etc/ssh/ssh_host_*

# Retirer les clés de construction ; Packer retire aussi la sienne (ssh_clear_authorized_keys).
if [ -d "/home/${BUILD_USER}" ]; then
  rm -rf "/home/${BUILD_USER}/.ssh"
  install -d -m 0700 -o "${BUILD_USER}" -g "${BUILD_USER}" "/home/${BUILD_USER}/.ssh" 2>/dev/null || true
fi
rm -f /root/.ssh/authorized_keys /root/.ssh/authorized_keys2

# Utilisateur de build dédié (si ce n'est pas debian) : le retirer après le provisionnement.
if [ "${BUILD_USER}" != "debian" ] && id "${BUILD_USER}" >/dev/null 2>&1; then
  step "Removing build user ${BUILD_USER}"
  userdel -r "${BUILD_USER}" 2>/dev/null || userdel "${BUILD_USER}" || true
fi

apt-get clean
rm -rf /var/lib/apt/lists/* /root/.npm /tmp/* /var/tmp/*
journalctl --rotate >/dev/null 2>&1 || true
journalctl --vacuum-time=1s >/dev/null 2>&1 || true
sync
step "Generic image ready"
