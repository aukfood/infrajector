# Repli : construire l'image injecteur directement sur OVH Public Cloud (API OpenStack).
# Chemin principal : ../build-qemu.sh (qcow2 neutre) puis ../import-openstack.sh.
# Même ../scripts/provision.sh que le build QEMU. Identifiants : variables OS_* (local/env-ovh).

packer {
  required_version = ">= 1.11.0"
  required_plugins {
    openstack = {
      source  = "github.com/hashicorp/openstack"
      version = "= 1.1.4" # version figée
    }
  }
}

locals {
  image_date = formatdate("YYYYMMDD", timestamp())
}

source "openstack" "injector" {
  # Identifiants, projet, domaines : OS_* de l'environnement. Région : var.region ou OS_REGION_NAME.
  region = var.region

  source_image_filter {
    filters {
      name = var.source_image
    }
    most_recent = true
  }
  flavor        = var.flavor
  instance_name = "packer-${var.image_name}"
  # Vide : Nova choisit le seul réseau du projet (Ext-Net). Si le projet a plusieurs
  # réseaux (erreur 409 « Multiple possible networks found »), network_id est
  # obligatoire : UUID d'Ext-Net de la région (openstack network list).
  networks        = var.network_id == "" ? null : [var.network_id]
  security_groups = var.security_groups
  instance_metadata = {
    packer = "build"
  }

  image_name       = var.image_name
  image_visibility = "private"
  image_tags       = ["injecteur-image", "packer"]
  metadata = {
    description = "Image injecteurs Playwright (Debian 13, Node.js ${var.nodejs_major_version}, dépendances Chromium${var.install_netbird ? ", agent NetBird" : ""}), construite par Packer le ${local.image_date} depuis ${var.source_image}."
  }

  communicator              = "ssh"
  ssh_username              = var.ssh_user
  ssh_ip_version            = "4"
  ssh_clear_authorized_keys = true
  ssh_timeout               = "15m"
}

build {
  name    = "injector-ovh"
  sources = ["source.openstack.injector"]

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
