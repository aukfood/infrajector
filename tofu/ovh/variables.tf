# Variables de la campagne chez OVH Public Cloud. Valeurs d'exemple uniquement.
# Les variables communes (campaign, injector_count, expiration, access_mode,
# username, ssh_public_key, results_dir) sont les mêmes qu'en ../proxmox.
# La taille des VM se règle ici par flavor (gabarit OVH), pas par vcpu / ram_mb.

variable "campaign" {
  description = "Identifiant de campagne (minuscules, chiffres, tirets), ex. test01."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,20}$", var.campaign))
    error_message = "campaign: 2 to 21 characters, lowercase letters, digits and hyphens."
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
  description = "Mode d'accès aux injecteurs. Seule valeur possible : ssh_direct."
  type        = string
  default     = "ssh_direct"
  validation {
    condition     = var.access_mode == "ssh_direct"
    error_message = "access_mode: only ssh_direct is supported."
  }
}

# --- OVH Public Cloud (OpenStack) ---
variable "region" {
  description = "Région OpenStack (ex. GRA9, SBG5, DE1). null = variable d'environnement OS_REGION_NAME."
  type        = string
  default     = null
}

variable "flavor" {
  description = "Gabarit (flavor) OVH des injecteurs (défaut d2-8 : 4 vCPU / 8 Go). La RAM et les vCPU viennent du gabarit, pas de variables OpenTofu."
  type        = string
  default     = "d2-8"
  validation {
    condition     = length(trimspace(var.flavor)) > 0
    error_message = "flavor: a non-empty OpenStack flavor name."
  }
}

variable "image_name" {
  description = "Nom de l'image OpenStack : « Debian 13 » (image publique OVH) ou l'image modèle d'injecteur (injector-debian13)."
  type        = string
  default     = "Debian 13"
}

variable "network" {
  description = "Réseau des instances. Ext-Net = réseau public OVH (IPv4 publique par instance)."
  type        = string
  default     = "Ext-Net"
}

variable "security_groups" {
  description = "Groupes de sécurité OpenStack. Le groupe « default » d'OVH laisse tout passer ; en mettre un plus strict (SSH depuis la machine Ansible seulement) si besoin."
  type        = list(string)
  default     = ["default"]
}

variable "openstack_tags" {
  description = "Poser aussi les tags OpenStack (en plus des métadonnées). false si l'API refuse les tags."
  type        = bool
  default     = true
}

# --- Accès ---
variable "username" {
  description = "Utilisateur non root des instances : l'utilisateur debian de l'image est renommé ainsi par cloud-init (même valeur que « utilisateur » côté Ansible)."
  type        = string
  default     = "injector"
  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,31}$", var.username))
    error_message = "username: valid lowercase Linux user name."
  }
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
