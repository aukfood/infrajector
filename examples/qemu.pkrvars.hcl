# Image neutre des injecteurs (constructeur QEMU, packer/build-qemu.sh).
# À copier vers local/qemu.pkrvars.hcl. Placeholders uniquement.
# Aucun identifiant de fournisseur ici : le build tourne en local (KVM).
# Image de départ : Debian 13 genericcloud officielle (cloud.debian.org), comme
# le build Proxmox (SHA512SUMS). « latest » ou une publication datée.

# debian_release = "AAAAMMJJ-N"
# image_name_prefix = "injector-debian13"
# disk_size = "10G"
# accelerator = "kvm"   # tcg si /dev/kvm est indisponible (très lent) : ./build-qemu.sh --tcg
# vcpu = 2
# ram_mb = 2048
# ssh_user = "debian"
# playwright_version = "1.64.1"
# install_netbird = false   # défaut true : agent NetBird non inscrit (Ansible, netbird_enabled)

# Sortie : le script écrit par défaut dans local/images/
#   injector-debian13.qcow2 et le fichier .sha256 (un build remplace le fichier déjà présent)
# Conversion raw facultative : ./build-qemu.sh --raw …
