# Variables du build Proxmox par l'API. Valeurs d'exemple uniquement.
# Valeurs Proxmox : local/proxmox.pkrvars.hcl (copie de examples/proxmox.pkrvars.hcl).

# --- Accès Proxmox : lus dans l'environnement, comme OpenTofu (local/env-proxmox) ---
variable "proxmox_ve_endpoint" {
  description = "URL Proxmox, format https://hote:8006/ (variable d'environnement PROXMOX_VE_ENDPOINT)."
  type        = string
  default     = env("PROXMOX_VE_ENDPOINT")
  validation {
    condition     = can(regex("^https://[^/]+/?$", var.proxmox_ve_endpoint))
    error_message = "PROXMOX_VE_ENDPOINT is missing or invalid: source local/env-proxmox (format https://host:8006/)."
  }
}

variable "proxmox_ve_api_token" {
  description = "Jeton API, format utilisateur@royaume!nom=secret (variable d'environnement PROXMOX_VE_API_TOKEN)."
  type        = string
  default     = env("PROXMOX_VE_API_TOKEN")
  sensitive   = true
  validation {
    condition     = can(regex("^[^@=]+@[^!=]+![^=]+=.+$", var.proxmox_ve_api_token))
    error_message = "PROXMOX_VE_API_TOKEN is missing or invalid: source local/env-proxmox (format user@realm!name=secret)."
  }
}

variable "proxmox_insecure" {
  description = "true : certificat Proxmox non vérifié (certificat auto-signé)."
  type        = bool
  default     = false
}

# --- Proxmox ---
variable "proxmox_node" {
  type    = string
  default = "pve1"
}

variable "pool" {
  description = "Pool Proxmox de la base temporaire et du modèle. Obligatoire si le jeton n'a de droits que sur un pool. \"\" = aucun pool."
  type        = string
  default     = ""
}

variable "base_vm_id" {
  description = "VMID de la base : base temporaire créée depuis l'image Debian (temporary_base = true), ou modèle existant cloné tel quel (temporary_base = false)."
  type        = number
  default     = 9099
}

variable "temporary_base" {
  description = "true : base créée depuis l'image cloud Debian puis supprimée (défaut). false : clone d'un modèle existant base_vm_id, jamais modifié ni supprimé."
  type        = bool
  default     = true
}

variable "import_storage" {
  description = "Stockage fichier avec le contenu « import » (Proxmox 8.4+) où Proxmox télécharge l'image qcow2."
  type        = string
  default     = "local"
}

# --- Image Debian officielle ---
variable "debian_version" {
  type    = number
  default = 13
}

variable "debian_codename" {
  type    = string
  default = "trixie"
}

variable "debian_release" {
  description = "« latest » ou une publication datée de cloud.debian.org (reproductible), ex. AAAAMMJJ-N."
  type        = string
  default     = "latest"
  validation {
    condition     = can(regex("^(latest|[0-9]{8}-[0-9]+)$", var.debian_release))
    error_message = "The debian_release value must be « latest » or a dated AAAAMMJJ-N publication."
  }
}

variable "debian_architecture" {
  type    = string
  default = "amd64"
}

variable "image_vm_id" {
  description = "VMID du nouveau modèle créé par Packer (doit être libre)."
  type        = number
  default     = 9100
  validation {
    condition     = var.image_vm_id >= 100 && var.image_vm_id != 9000
    error_message = "The image_vm_id value must be free, at least 100, and never 9000 (reserved). It must also differ from base_vm_id (checked by base-proxmox.sh)."
  }
}

variable "image_name" {
  description = "Nom du modèle d'injecteur (fixe, sans date). OpenTofu le retrouve par son VMID (image_vm_id)."
  type        = string
  default     = "injector-debian13"
}

variable "image_name_prefix" {
  description = "Ancien préfixe (une date y était ajoutée). Conservé pour les pkrvars existants, ignoré au profit de image_name."
  type        = string
  default     = "injector-debian13"
}

variable "storage" {
  description = "Stockage des disques : disque importé de la base, disque et lecteur cloud-init du modèle."
  type        = string
  default     = "local-lvm"
}

variable "network_bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  description = "VLAN de la carte réseau ; chaîne vide = pas de VLAN."
  type        = string
  default     = ""
}

variable "vcpu" {
  type    = number
  default = 2
}

variable "ram_mb" {
  type    = number
  default = 2048
}

# --- Réseau de la VM de construction (cloud-init) ---
variable "build_ipv4" {
  description = "Adresse CIDR fixe et libre pour la VM de construction (ex. 192.0.2.49/24), distincte des IP des injecteurs. Pas de dhcp : l'image Debian n'a pas d'agent QEMU pour donner l'IP à Packer."
  type        = string
  validation {
    condition     = can(cidrhost(var.build_ipv4, 0))
    error_message = "The build_ipv4 value must be a fixed CIDR address, for example 192.0.2.49/24 (dhcp is not possible)."
  }
}

variable "ipv4_gateway" {
  description = "Passerelle de la VM de construction (accès Internet : APT, NodeSource, npm)."
  type        = string
  default     = ""
}

variable "dns_servers" {
  description = "Serveurs DNS séparés par des espaces."
  type        = string
  default     = ""
}

# --- SSH (communicator) ---
variable "ssh_user" {
  description = "Utilisateur créé par cloud-init pour la construction (debian : usage des images Debian et OVH)."
  type        = string
  default     = "debian"
}

variable "ssh_private_key" {
  description = "Clé privée SSH ; vide = paire de clés temporaire générée par Packer (recommandé)."
  type        = string
  default     = ""
}

# --- Contenu de l'image ---
variable "nodejs_major_version" {
  type    = number
  default = 22
}

variable "nodesource_key_fingerprint" {
  description = "Empreinte de la clé NodeSource (même valeur que ansible/group_vars/all.yml)."
  type        = string
  default     = "6F71F525282841EEDAF851B42F59B5F99B1BE0B4"
}

variable "playwright_version" {
  description = "Version de playwright pour « install-deps » (paquets système seuls) ; idéalement celle du package-lock du projet."
  type        = string
  default     = "1.64.1"
}

variable "install_playwright_deps" {
  type    = bool
  default = true
}

variable "install_netbird" {
  description = "Agent NetBird dans l'image modèle d'injecteur (dépôt APT officiel), non inscrit et désactivé : Ansible l'inscrit si netbird_enabled=true."
  type        = bool
  default     = true
}

variable "netbird_key_fingerprint" {
  description = "Empreinte de la clé de signature du dépôt APT NetBird (vérifiée après téléchargement)."
  type        = string
  default     = "EFE37DF047DF7CCDF1FC54FA83F79AD029778355"
}
