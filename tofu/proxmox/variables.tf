# Variables de la campagne. Valeurs d'exemple uniquement (example.org, 192.0.2.0/24).

variable "campaign" {
  description = "Identifiant de campagne (minuscules, chiffres, tirets), ex. test01."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,20}$", var.campaign))
    error_message = "campaign: 2 to 21 characters, lowercase letters, digits and hyphens."
  }
}

variable "vcpu" {
  description = "Nombre de vCPU par injecteur (défaut 4)."
  type        = number
  default     = 4
  validation {
    condition     = var.vcpu >= 1 && floor(var.vcpu) == var.vcpu
    error_message = "vcpu: an integer >= 1."
  }
}

variable "ram_mb" {
  description = "RAM par injecteur, en Mio (défaut 8192, soit 8 Go)."
  type        = number
  default     = 8192
  validation {
    condition     = var.ram_mb >= 1 && floor(var.ram_mb) == var.ram_mb
    error_message = "ram_mb: an integer >= 1 (MiB)."
  }
}

variable "disk_gb" {
  description = "Taille du disque par injecteur, en Go (défaut 30)."
  type        = number
  default     = 30
  validation {
    condition     = var.disk_gb >= 1 && floor(var.disk_gb) == var.disk_gb
    error_message = "disk_gb: an integer >= 1."
  }
}

variable "injector_count" {
  description = "Nombre d'injecteurs de ce fournisseur (défaut 2). En campagne multi-fournisseur, full-cycle.yml passe ce nombre pour chaque fournisseur."
  type        = number
  default     = 2
  validation {
    condition     = var.injector_count >= 1 && floor(var.injector_count) == var.injector_count
    error_message = "injector_count: an integer >= 1."
  }
}

variable "leader_enabled" {
  description = "true : le 1er injecteur est le leader. false : tous followers (leader chez un autre fournisseur)."
  type        = bool
  default     = true
}

variable "name_code" {
  description = "Code ajouté aux noms (inj-<campaign>-<code>-NN) pour éviter les collisions entre fournisseurs. \"\" = inj-<campaign>-NN."
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^([a-z0-9]{1,5})?$", var.name_code))
    error_message = "name_code: empty or 1 to 5 lowercase letters or digits."
  }
}

variable "inventory_file" {
  description = "Nom du fichier d'inventaire dans <results_dir>/<campaign>/ (inventory-<fournisseur>.json en multi-fournisseur)."
  type        = string
  default     = "inventory.json"
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._-]*\\.json$", var.inventory_file))
    error_message = "inventory_file: a plain file name ending in .json."
  }
}

variable "expiration" {
  description = "Date d'expiration AAAAMMJJ, posée en étiquette (purge à prévoir)."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{8}$", var.expiration))
    error_message = "expiration: YYYYMMDD format."
  }
}

variable "access_mode" {
  description = "Mode d'accès aux injecteurs. Seule valeur possible : ssh_direct (clé de campagne via cloud-init). Gardée pour la compatibilité des tfvars existants."
  type        = string
  default     = "ssh_direct"
  validation {
    condition     = var.access_mode == "ssh_direct"
    error_message = "access_mode: only ssh_direct is supported."
  }
}

# --- Proxmox ---
variable "proxmox_node" {
  type    = string
  default = "pve1"
}
variable "template_vm_id" {
  description = "VMID du modèle (Debian 13 + qemu-guest-agent). Défaut 9100 = image Packer ou qcow2 importé (packer/). Repli : cloner un modèle existant (VMID au choix, ex. un ancien modèle cloud-init). Peut être surchargé par injector_placements[].template_vm_id."
  type        = number
  default     = 9100
}
variable "pool_id" {
  description = "Pool Proxmox des VM. Obligatoire si le jeton n'a de droits que sur un pool (le modèle doit être dans ce pool). \"\" = aucun pool."
  type        = string
  default     = ""
}
variable "vm_id_range" {
  description = "Plage de VMID des injecteurs, bornes incluses, ex. { start = 9200, end = 9999 }. Renseignée : tofu tire lui-même des VMID tous différents dans la plage (random_shuffle) et les donne aux VM. null = VMID libre suivant de Proxmox. Garder une plage large réservée aux injecteurs : un VMID déjà pris par une autre VM du cluster fait échouer le clone."
  type = object({
    start = number
    end   = number
  })
  default = null
  validation {
    condition     = var.vm_id_range == null ? true : (var.vm_id_range.start >= 100 && var.vm_id_range.end > var.vm_id_range.start && var.vm_id_range.end <= 999999999)
    error_message = "vm_id_range: start >= 100 and end > start."
  }
}
variable "template_node" {
  description = "Nœud qui héberge le modèle (clone.node_name), si différent du nœud de la VM. null = même nœud que la VM. Clone inter-nœuds non testé."
  type        = string
  default     = null
}
variable "full_clone" {
  type    = bool
  default = true
}
variable "disk_datastore" {
  type    = string
  default = "local-lvm"
}
variable "network_bridge" {
  type    = string
  default = "vmbr0"
}
variable "vlan_id" {
  type    = number
  default = null
}
variable "injector_placements" {
  description = "Placement optionnel d'un injecteur par nœud / VLAN. Liste vide (défaut) : un nœud, un pont, adresses ipv4_network ou ipv4_addresses. Sinon les entrées sont dépliées selon count (défaut 1), dans l'ordre (leader en premier) ; la somme des count doit être >= injector_count. ipv4 et gateway facultatifs : ipv4 vient du bloc ipv4_network ou de ipv4_addresses, gateway de ipv4_gateway. Voir examples/cluster.tfvars."
  type = list(object({
    node           = string
    vlan_id        = optional(number)
    ipv4           = optional(string)
    gateway        = optional(string)
    count          = optional(number, 1)
    bridge         = optional(string)
    template_vm_id = optional(number)
    datastore      = optional(string)
  }))
  default = []
  validation {
    condition     = alltrue([for p in var.injector_placements : p.count >= 1 && floor(p.count) == p.count])
    error_message = "injector_placements: count must be an integer >= 1."
  }
  validation {
    # ipv4 explicite sur une entrée répétée : toutes les VM auraient la même adresse.
    condition     = alltrue([for p in var.injector_placements : p.ipv4 == null || p.count == 1])
    error_message = "injector_placements: ipv4 can only be set on an entry with count = 1."
  }
}
variable "proxmox_insecure" {
  type    = bool
  default = false
}
# --- Réseau ---
# Bloc d'adresses : injecteur i = ipv4_first_host + i dans ipv4_network.
variable "ipv4_network" {
  description = "Réseau CIDR des injecteurs, ex. 192.0.2.0/24. Renseigné : l'injecteur i reçoit ipv4_first_host + i (sauf ipv4 explicite dans un placement). Vide = utiliser ipv4_addresses."
  type        = string
  default     = ""
  validation {
    condition     = var.ipv4_network == "" || (length(split("/", var.ipv4_network)) == 2 && can(cidrhost(var.ipv4_network, 0)))
    error_message = "ipv4_network: a CIDR network, for example 192.0.2.0/24."
  }
}
variable "ipv4_first_host" {
  description = "Numéro d'hôte de la première adresse dans ipv4_network (ex. 51 pour 192.0.2.51/24). null = 0."
  type        = number
  default     = null
  validation {
    condition     = var.ipv4_first_host == null ? true : (var.ipv4_first_host >= 0 && floor(var.ipv4_first_host) == var.ipv4_first_host)
    error_message = "ipv4_first_host: an integer >= 0."
  }
}
variable "ipv4_addresses" {
  description = "Une adresse CIDR par injecteur, dans l'ordre (leader en premier). Ignorée si ipv4_network est renseigné (sauf ipv4 explicite dans un placement)."
  type        = list(string)
  default     = ["192.0.2.50/24", "192.0.2.51/24", "192.0.2.52/24"]
}
variable "ipv4_gateway" {
  type    = string
  default = "192.0.2.1"
}
variable "dns_servers" {
  type    = list(string)
  default = ["192.0.2.53"]
}

# --- Accès ---
variable "username" {
  description = "Utilisateur non root créé sur chaque VM."
  type        = string
  default     = "injector"
}
variable "ssh_public_key" {
  description = "Clé PUBLIQUE de campagne (machine Ansible -> VM). Jamais de clé privée ici."
  type        = string
}

# --- Résultats ---
variable "results_dir" {
  description = "Dossier des résultats sur la machine Ansible. Défaut relatif au dossier tofu/<fournisseur> (local/results du dépôt) ; full-cycle.yml passe un chemin absolu."
  type        = string
  default     = "../../local/results"
}
