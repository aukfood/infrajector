# Construire le modèle injecteur directement sur Proxmox, par l'API seule (aucun SSH
# sur le nœud). Autre chemin, avec SSH root sur le nœud : ../build-qemu.sh puis
# ../import-proxmox.sh.
# Trois étapes lancées dans l'ordre par ./build.sh (ne pas lancer « packer build . »
# sans -only) : base, injector, cleanup. Le plugin Proxmox (1.2.4) ne sait pas
# importer un qcow2 (#29, #327).

packer {
  required_version = ">= 1.11.0"
  required_plugins {
    proxmox = {
      source  = "github.com/hashicorp/proxmox"
      version = "= 1.2.4"
    }
  }
}

locals {
  image_date = formatdate("YYYYMMDD", timestamp())
  image_name = var.image_name
  # PROXMOX_VE_ENDPOINT (https://hote:8006/) -> URL d'API attendue par le plugin.
  proxmox_url = "${trimsuffix(var.proxmox_ve_endpoint, "/")}/api2/json"
  # PROXMOX_VE_API_TOKEN = utilisateur@royaume!name=secret -> identifiant et secret séparés.
  proxmox_token_id = try(regex("^([^=]+)=", var.proxmox_ve_api_token)[0], "")
  # Image Debian : « latest » ou une publication datée (reproductible, debian_release).
  debian_base_url = "https://cloud.debian.org/images/cloud/${var.debian_codename}/${var.debian_release}"
  debian_image    = "debian-${var.debian_version}-genericcloud-${var.debian_architecture}${var.debian_release == "latest" ? "" : "-${var.debian_release}"}.qcow2"
  # La base n'a pas d'agent QEMU (il est installé par provision.sh) : Packer se connecte
  # donc à l'IP fixe donnée dans build_ipv4.
  build_ip = split("/", var.build_ipv4)[0]
  # Paramètres non secrets de base-proxmox.sh (le jeton vient de l'environnement).
  env_base = [
    "NODE=${var.proxmox_node}",
    "POOL=${var.pool}",
    "BASE_VMID=${var.base_vm_id}",
    "BASE_TAG=packer-base",
    "IMAGE_VMID=${var.image_vm_id}",
    "TEMPORARY_BASE=${var.temporary_base}",
    "DISK_STORAGE=${var.storage}",
    "IMPORT_STORAGE=${var.import_storage}",
    "BRIDGE=${var.network_bridge}",
    "VLAN=${var.vlan_id}",
    "DEBIAN_URL_BASE=${local.debian_base_url}",
    "DEBIAN_IMAGE=${local.debian_image}",
    "PROXMOX_INSECURE=${var.proxmox_insecure}",
  ]
}

local "proxmox_secret" {
  expression = try(regex("^[^=]+=(.+)$", var.proxmox_ve_api_token)[0], "")
  sensitive  = true
}

# Étapes 1 et 3 : rien à démarrer, seulement base-proxmox.sh sur le PC.
source "null" "base" {
  communicator = "none"
}

source "proxmox-clone" "injector" {
  proxmox_url              = local.proxmox_url
  username                 = local.proxmox_token_id
  token                    = local.proxmox_secret
  insecure_skip_tls_verify = var.proxmox_insecure
  task_timeout             = "10m"

  node            = var.proxmox_node
  pool            = var.pool # "" = aucun pool
  clone_vm_id     = var.base_vm_id
  full_clone      = true
  vm_id           = var.image_vm_id
  vm_name         = "packer-${local.image_name}"
  onboot          = false
  qemu_agent      = true
  os              = "l26"
  cores           = var.vcpu
  memory          = var.ram_mb
  cpu_type        = "host"
  scsi_controller = "virtio-scsi-single"
  boot            = "order=scsi0"
  serials         = ["socket"]
  vga {
    type = "serial0"
  }

  network_adapters {
    model    = "virtio"
    bridge   = var.network_bridge
    vlan_tag = var.vlan_id
    firewall = false
  }

  # Cloud-init de la VM de construction : utilisateur et clé du communicator SSH
  # (posés par le plugin), adresse IP fixe (ssh_host ci-dessous).
  ipconfig {
    ip      = var.build_ipv4
    gateway = var.ipv4_gateway
  }
  nameserver = var.dns_servers

  # Lecteur cloud-init vide ajouté au modèle final (OpenTofu le remplit à chaque clone).
  cloud_init              = true
  cloud_init_storage_pool = var.storage

  template_name        = local.image_name
  template_description = "Image injecteurs Playwright (Debian 13, Node.js ${var.nodejs_major_version}, dépendances Chromium${var.install_netbird ? ", agent NetBird" : ""}), construite par Packer le ${local.image_date} depuis ${var.temporary_base ? "${local.debian_base_url}/${local.debian_image}" : "la VM ${var.base_vm_id}"}. Ne pas modifier à la main."
  tags                 = "template;injecteur-image;packer"

  communicator              = "ssh"
  ssh_host                  = local.build_ip
  ssh_username              = var.ssh_user
  ssh_private_key_file      = var.ssh_private_key
  ssh_clear_authorized_keys = true
  ssh_timeout               = "15m"
}

build {
  name    = "base"
  sources = ["source.null.base"]

  provisioner "shell-local" {
    environment_vars = local.env_base
    inline           = ["'${path.root}/base-proxmox.sh' create"]
  }
}

build {
  name    = "injector"
  sources = ["source.proxmox-clone.injector"]

  provisioner "shell" {
    script          = "${path.root}/../scripts/provision.sh"
    execute_command = "chmod +x {{ .Path }}; sudo env {{ .Vars }} {{ .Path }}"
    environment_vars = [
      "NODEJS_MAJOR=${var.nodejs_major_version}",
      "NODESOURCE_FINGERPRINT=${var.nodesource_key_fingerprint}",
      "PLAYWRIGHT_VERSION=${var.playwright_version}",
      "INSTALL_PLAYWRIGHT_DEPS=${var.install_playwright_deps}",
      "INSTALL_NETBIRD=${var.install_netbird}",
      "NETBIRD_FINGERPRINT=${var.netbird_key_fingerprint}",
    ]
  }

  post-processor "manifest" {
    output     = "${path.root}/manifest.json"
    strip_path = true
  }
}

build {
  name    = "cleanup"
  sources = ["source.null.base"]

  provisioner "shell-local" {
    environment_vars = local.env_base
    inline           = ["'${path.root}/base-proxmox.sh' delete"]
  }
}
