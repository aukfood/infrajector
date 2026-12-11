# Injecteurs temporaires d'une campagne (leader + followers).
# Un état OpenTofu par campagne (workspace = identifiant de campagne) : un destroy
# ne peut toucher que les VM de CETTE campagne.

terraform {
  required_version = ">= 1.6"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.66" # à aligner sur la version retenue
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  # État local dans local/ du dépôt (chemin relatif à tofu/proxmox), un fichier par workspace.
  # full-cycle.yml passe -backend-config=workspace_dir=<tofu_state_root>-proxmox.
  # Sélection du workspace : variable d'environnement TF_WORKSPACE=<campaign>.
  backend "local" {
    workspace_dir = "../../local/tofu-state-proxmox"
  }
}

# Identifiants Proxmox lus dans l'environnement (local/env-proxmox) :
# PROXMOX_VE_ENDPOINT, PROXMOX_VE_API_TOKEN. Aucun secret ici.
# Pas de bloc ssh : aucun snippet n'est déposé sur le nœud, tout passe par l'API.
provider "proxmox" {
  insecure = var.proxmox_insecure
}

locals {
  use_placements = length(var.injector_placements) > 0
  # Nombre de VM de ce fournisseur (injector_count, défaut 2).
  injector_count = var.injector_count
  # inj-<campaign>-NN, ou inj-<campaign>-<code>-NN si name_code est renseigné.
  name_prefix = var.name_code == "" ? "inj-${var.campaign}" : "inj-${var.campaign}-${var.name_code}"

  # Placements dépliés : une entrée avec count = N donne N placements consécutifs identiques.
  expanded_placements = flatten([
    for p in var.injector_placements : [
      for _ in range(p.count) : p
    ]
  ])

  # Bloc d'adresses : préfixe repris du réseau (192.0.2.0/24 -> 24).
  use_ipv4_block  = var.ipv4_network != ""
  ipv4_prefix     = try(split("/", var.ipv4_network)[1], "")
  ipv4_first_host = coalesce(var.ipv4_first_host, 0)

  # Adresse de l'injecteur i (i = rang dans les placements dépliés).
  # Priorité : ipv4 du placement, puis bloc ipv4_network, puis ipv4_addresses[i].
  # ipv4_addresses a une valeur par défaut non vide : le bloc passe donc avant la liste.
  # "" = aucune adresse disponible (voir la precondition ci-dessous).
  injector_ipv4 = [
    for i in range(local.injector_count) : try(coalesce(
      local.use_placements ? try(local.expanded_placements[i].ipv4, null) : null,
      local.use_ipv4_block ? try("${cidrhost(var.ipv4_network, local.ipv4_first_host + i)}/${local.ipv4_prefix}", null) : null,
      try(var.ipv4_addresses[i], null)
    ), "")
  ]

  # Correspondance stable : noms triés des injecteurs -> VMID tirés, dans l'ordre.
  shuffled_vm_ids = one(random_shuffle.vm_ids[*].result)
  injector_vm_ids = {
    for idx, name in sort(keys(local.injectors)) :
    name => local.shuffled_vm_ids == null ? null : tonumber(local.shuffled_vm_ids[idx])
  }

  # 01 = leader (si leader_enabled), les suivants = followers.
  # gateway : celui du placement, sinon ipv4_gateway.
  injectors = {
    for i in range(local.injector_count) :
    format("%s-%02d", local.name_prefix, i + 1) => {
      role           = i == 0 && var.leader_enabled ? "leader" : "follower"
      ipv4           = local.injector_ipv4[i]
      gateway        = local.use_placements ? coalesce(try(local.expanded_placements[i].gateway, null), var.ipv4_gateway) : var.ipv4_gateway
      node           = local.use_placements ? try(local.expanded_placements[i].node, var.proxmox_node) : var.proxmox_node
      bridge         = local.use_placements ? coalesce(try(local.expanded_placements[i].bridge, null), var.network_bridge) : var.network_bridge
      vlan_id        = local.use_placements ? (try(local.expanded_placements[i].vlan_id, null) != null ? local.expanded_placements[i].vlan_id : var.vlan_id) : var.vlan_id
      template_vm_id = local.use_placements ? coalesce(try(local.expanded_placements[i].template_vm_id, null), var.template_vm_id) : var.template_vm_id
      datastore      = local.use_placements ? coalesce(try(local.expanded_placements[i].datastore, null), var.disk_datastore) : var.disk_datastore
    }
  }
}

# vm_id_range renseigné : tofu tire lui-même les VMID, tous différents, dans la plage
# (bornes incluses) avec random_shuffle, puis les donne aux VM. Le tirage du fournisseur
# Proxmox (random_vm_ids) peut donner le même VMID à deux clones lancés en parallèle.
# null : VMID libre suivant de Proxmox.
resource "random_shuffle" "vm_ids" {
  count = var.vm_id_range == null ? 0 : 1
  # Valeur factice quand la plage est absente (ressource non créée).
  input        = var.vm_id_range == null ? ["0"] : [for id in range(var.vm_id_range.start, var.vm_id_range.end + 1) : tostring(id)]
  result_count = local.injector_count
}

resource "proxmox_virtual_environment_vm" "injector" {
  for_each  = local.injectors
  name      = each.key
  node_name = each.value.node
  # null : VMID libre suivant de Proxmox.
  vm_id = local.injector_vm_ids[each.key]
  # Étiquettes Proxmox : minuscules, chiffres, - _ . seulement.
  tags        = ["injector", "campaign-${var.campaign}", "role-${each.value.role}", "expire-${var.expiration}"]
  description = "Injecteur temporaire, campagne ${var.campaign}, rôle ${each.value.role}, expire le ${var.expiration}. Géré par OpenTofu : ne pas modifier à la main."
  on_boot     = false
  # Injecteurs jetables, résultats déjà récupérés : arrêt immédiat au destroy,
  # sans attendre une extinction propre (jusqu'à 30 min si la VM ne répond pas).
  stop_on_destroy = true
  # Pool Proxmox (jeton limité à un pool : obligatoire, sinon refus). "" = aucun pool.
  pool_id = var.pool_id

  clone {
    vm_id = each.value.template_vm_id
    full  = var.full_clone
    # Nœud source du modèle, si différent de celui de la VM (clone inter-nœuds).
    # Non testé. null = même nœud que la VM.
    node_name = var.template_node
    # Datastore cible après une migration de clone (stockage local, nœuds distincts).
    datastore_id = (
      var.template_node != null && each.value.node != var.template_node ?
      each.value.datastore : null
    )
  }

  agent {
    enabled = true # qemu-guest-agent attendu dans le modèle
  }

  cpu {
    cores = var.vcpu
    type  = "host"
  }

  memory {
    dedicated = var.ram_mb
  }

  disk {
    datastore_id = each.value.datastore
    interface    = "scsi0"
    size         = var.disk_gb
  }

  network_device {
    bridge  = each.value.bridge
    vlan_id = each.value.vlan_id
  }

  initialization {
    datastore_id = each.value.datastore
    ip_config {
      ipv4 {
        address = each.value.ipv4
        gateway = each.value.gateway
      }
    }
    dns {
      servers = var.dns_servers
    }
    # Utilisateur et clé publique de campagne posés par le cloud-init natif de Proxmox
    # (SSH direct par clé, sans snippet ni user-data personnalisé).
    user_account {
      username = var.username
      keys     = [var.ssh_public_key]
    }
  }

  lifecycle {
    precondition {
      condition     = alltrue([for a in local.injector_ipv4 : a != ""])
      error_message = "No IPv4 address for every injector: set ipv4_network (block, e.g. 192.0.2.0/24 with ipv4_first_host) or one ipv4_addresses entry per injector, or ipv4 in each placement. If ipv4_network is set, check that ipv4_first_host + injector_count - 1 stays inside the network."
    }
    precondition {
      condition     = !local.use_placements || length(local.expanded_placements) >= local.injector_count
      error_message = "injector_placements: at least injector_count entries (sum of count)."
    }
    precondition {
      condition     = terraform.workspace == var.campaign
      error_message = "The OpenTofu workspace (TF_WORKSPACE) must be identical to var.campaign."
    }
    # random_shuffle répète des valeurs si result_count dépasse la taille de la plage.
    precondition {
      condition     = var.vm_id_range == null || var.vm_id_range.end - var.vm_id_range.start + 1 >= local.injector_count
      error_message = "vm_id_range must contain at least injector_count VMIDs (bounds included)."
    }
  }
}

# Inventaire / manifeste de la campagne, écrit dans results_dir.
# Lu par le playbook Ansible (run-test.yml). Aucun secret dedans.
resource "local_file" "inventory" {
  filename        = "${var.results_dir}/${var.campaign}/${var.inventory_file}"
  file_permission = "0640"
  content = jsonencode({
    campaign    = var.campaign
    expiration  = var.expiration
    access_mode = var.access_mode
    injectors = [
      for name, vm in proxmox_virtual_environment_vm.injector : {
        name  = name
        role  = local.injectors[name].role
        vm_id = vm.vm_id
        ipv4  = split("/", local.injectors[name].ipv4)[0]
        node  = local.injectors[name].node
      }
    ]
  })
}
