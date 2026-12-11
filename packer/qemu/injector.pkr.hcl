# Image de base des injecteurs, neutre vis-à-vis du fournisseur (constructeur QEMU).
# Part de la même image officielle Debian 13 genericcloud (cloud.debian.org, SHA512SUMS)
# que le build Proxmox, et du même ../scripts/provision.sh que Proxmox et packer/ovh.
# Seed cloud-init NoCloud (CD cidata) pour que Packer se connecte en SSH ; accélération
# KVM (repli TCG documenté, très lent) ; sans affichage (headless).
# Résultat : un qcow2 compressé injector-debian13.qcow2 (nom fixe) et un fichier sha256.
# Un build remplace le fichier déjà présent. La date reste dans les métadonnées du seed.
# Import OpenStack (OVH, IONOS) : ../import-openstack.sh.
# Import Proxmox : ../import-proxmox.sh. Scaleway (import S3) : pas encore.

packer {
  required_version = ">= 1.11.0"
  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "= 1.1.8" # version figée
    }
  }
}

locals {
  image_date       = formatdate("YYYYMMDD", timestamp())
  image_name       = var.image_name_prefix
  image_file       = "${local.image_name}.qcow2"
  debian_base_url  = "https://cloud.debian.org/images/cloud/${var.debian_codename}/${var.debian_release}"
  debian_image     = "debian-${var.debian_version}-genericcloud-${var.debian_architecture}${var.debian_release == "latest" ? "" : "-${var.debian_release}"}.qcow2"
  output_directory = var.output_directory != "" ? var.output_directory : "${path.root}/output"
}

source "qemu" "injector" {
  # qcow2 genericcloud (pas une ISO) : disk_image = true.
  iso_url          = "${local.debian_base_url}/${local.debian_image}"
  iso_checksum     = "file:${local.debian_base_url}/SHA512SUMS"
  disk_image       = true
  format           = "qcow2"
  disk_compression = true
  disk_size        = var.disk_size
  disk_interface   = "virtio"
  net_device       = "virtio-net"

  vm_name          = local.image_file
  output_directory = local.output_directory
  accelerator      = var.accelerator
  cpus             = var.vcpu
  memory           = var.ram_mb
  headless         = true
  qemu_binary      = "qemu-system-x86_64"

  # Seed NoCloud : cloud-init monte le CD étiqueté cidata et installe la clé de build.
  cd_label = "cidata"
  cd_content = {
    "meta-data" = "instance-id: packer-${local.image_name}-${local.image_date}\nlocal-hostname: packer-injector\n"
    "user-data" = templatefile("${path.root}/user-data.pkrtpl", {
      ssh_user       = var.ssh_user
      ssh_public_key = var.ssh_public_key
    })
  }

  communicator              = "ssh"
  ssh_username              = var.ssh_user
  ssh_private_key_file      = var.ssh_private_key == "" ? null : var.ssh_private_key
  ssh_clear_authorized_keys = true
  ssh_timeout               = "20m"
  shutdown_command          = "sudo systemctl poweroff"
}

build {
  name    = "injector-qemu"
  sources = ["source.qemu.injector"]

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

  # Complément pour une image générique (utilisateur/clé de build, cloud-init --machine-id).
  provisioner "shell" {
    script          = "${path.root}/../scripts/finalize-generic.sh"
    execute_command = "chmod +x {{ .Path }}; sudo env {{ .Vars }} {{ .Path }}"
    environment_vars = [
      "BUILD_USER=${var.ssh_user}",
    ]
  }

  post-processor "manifest" {
    output     = "${path.root}/manifest.json"
    strip_path = true
  }
}
