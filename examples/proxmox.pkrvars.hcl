# Build Packer direct sur Proxmox par l'API, sans SSH sur le nœud (packer/proxmox/build.sh). À copier vers local/proxmox.pkrvars.hcl et à adapter. Placeholders uniquement.
# Les identifiants Proxmox ne vont pas ici : ils viennent de l'environnement
# (PROXMOX_VE_ENDPOINT, PROXMOX_VE_API_TOKEN, voir local/env-proxmox).
proxmox_insecure    = true # certificat auto-signé
proxmox_node       = "pve1"
# pool             = "<POOL>"   # jeton limité à un pool : obligatoire (base et modèle créés dedans)
base_vm_id          = 9099        # base temporaire (VMID libre), supprimée en fin de build
image_vm_id         = 9100        # nouveau modèle, VMID libre
# image_name        = "injector-debian13"   # nom du modèle, fixe ; OpenTofu le retrouve par le VMID
storage            = "local-lvm" # même stockage que disk_datastore des tfvars
import_storage     = "local"     # stockage FICHIER avec le contenu « import » (image qcow2), pas RBD/LVM
network_bridge         = "vmbr0"
# vlan_id           = "20"

# Image Debian : "latest" ou une publication datée de cloud.debian.org (reproductible).
# debian_release = "AAAAMMJJ-N"

# VM de construction : une IP FIXE libre du réseau Proxmox (pas de dhcp : l'image Debian n'a pas
# d'agent QEMU, Packer se connecte à cette adresse). Ne pas réutiliser une IP
# d'injecteur (ex. .49 ici, .50 et suivantes dans proxmox.tfvars).
build_ipv4 = "192.0.2.49/24"
ipv4_gateway   = "192.0.2.1"
dns_servers      = "192.0.2.53"

# ssh_user = "debian"
# ssh_private_key  = "/home/<UTILISATEUR>/.ssh/infrajector"   # vide = clé temporaire
# playwright_version = "1.64.1"
# install_netbird = false   # défaut true : agent NetBird non inscrit (Ansible, netbird_enabled)
