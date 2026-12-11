# Injecteurs temporaires d'une campagne (leader + followers) chez OVH Public Cloud
# (API OpenStack).
# Même principe que ../proxmox : un état OpenTofu par campagne (workspace = campaign),
# un destroy ne touche que les instances de CETTE campagne, et le même inventory.json
# pour Ansible (run-test.yml).

terraform {
  required_version = ">= 1.6"
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.4.0" # 3.4.x seulement
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
  # État local dans local/ du dépôt (chemin relatif à tofu/ovh), séparé de celui de Proxmox,
  # un fichier par workspace. full-cycle.yml passe -backend-config=workspace_dir=<tofu_state_root>-ovh.
  backend "local" {
    workspace_dir = "../../local/tofu-state-ovh"
  }
}

# Identifiants OpenStack lus dans l'environnement, comme le fichier openrc d'OVH :
# OS_AUTH_URL, OS_USERNAME, OS_PASSWORD, OS_PROJECT_ID (ou OS_TENANT_NAME),
# OS_USER_DOMAIN_NAME, OS_PROJECT_DOMAIN_NAME, OS_REGION_NAME. Aucun secret ici.
provider "openstack" {
  region = var.region # null : OS_REGION_NAME
}

locals {
  # Nombre de VM de ce fournisseur (injector_count, défaut 2).
  injector_count = var.injector_count
  # inj-<campaign>-NN, ou inj-<campaign>-<code>-NN si name_code est renseigné.
  name_prefix = var.name_code == "" ? "inj-${var.campaign}" : "inj-${var.campaign}-${var.name_code}"

  # 01 = leader (si leader_enabled), les suivants = followers (mêmes noms que sur Proxmox).
  injectors = {
    for i in range(local.injector_count) :
    format("%s-%02d", local.name_prefix, i + 1) => {
      role = i == 0 && var.leader_enabled ? "leader" : "follower"
    }
  }

  # Même résultat que le cloud-init natif de Proxmox (ciuser) : l'utilisateur par défaut
  # de l'image (debian) est renommé en var.username, avec la règle sudo de cloud-init
  # et la clé publique de campagne. Avec username = "debian", rien n'est renommé.
  user_data = <<-EOT
    #cloud-config
    user: ${var.username}
    ssh_authorized_keys:
      - ${var.ssh_public_key}
  EOT
}

# Image par nom (« Debian 13 » d'OVH, ou l'image Packer) : la plus récente
# si plusieurs images portent ce nom.
data "openstack_images_image_v2" "image" {
  name        = var.image_name
  most_recent = true
}

# Paire de clés propre à la campagne (clé PUBLIQUE de campagne), supprimée au destroy.
resource "openstack_compute_keypair_v2" "campaign" {
  name       = "inj-${var.campaign}"
  public_key = var.ssh_public_key
}

resource "openstack_compute_instance_v2" "injector" {
  for_each        = local.injectors
  name            = each.key
  image_id        = data.openstack_images_image_v2.image.id
  flavor_name     = var.flavor
  key_pair        = openstack_compute_keypair_v2.campaign.name
  security_groups = var.security_groups
  user_data       = local.user_data

  # Mêmes informations que les étiquettes Proxmox, en métadonnées (pour une future purge)
  # et en tags OpenStack (filtrables : openstack server list --tags campaign-<id>).
  metadata = {
    injector   = "yes"
    campaign   = var.campaign
    role       = each.value.role
    expire     = var.expiration
    managed_by = "opentofu"
  }
  tags = var.openstack_tags ? ["injector", "campaign-${var.campaign}", "role-${each.value.role}", "expire-${var.expiration}"] : null

  # Réseau public d'OVH : une IPv4 publique par instance, aucun routeur ni IP flottante.
  network {
    name = var.network
  }

  lifecycle {
    precondition {
      condition     = terraform.workspace == var.campaign
      error_message = "The OpenTofu workspace (TF_WORKSPACE) must be identical to var.campaign."
    }
  }
}

# Inventaire / manifeste de la campagne : MÊME format que ../proxmox (lu par run-test.yml).
# vm_id = identifiant OpenStack de l'instance (UUID, texte ; non utilisé par Ansible).
resource "local_file" "inventory" {
  filename        = "${var.results_dir}/${var.campaign}/${var.inventory_file}"
  file_permission = "0640"
  content = jsonencode({
    campaign    = var.campaign
    expiration  = var.expiration
    access_mode = var.access_mode
    injectors = [
      for name, vm in openstack_compute_instance_v2.injector : {
        name  = name
        role  = local.injectors[name].role
        vm_id = vm.id
        ipv4  = vm.access_ip_v4
      }
    ]
  })
}
