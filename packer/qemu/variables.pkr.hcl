# Variables de l'image neutre (constructeur QEMU). Valeurs d'exemple uniquement.
# Valeurs locales : local/qemu.pkrvars.hcl (copie de examples/qemu.pkrvars.hcl).

# --- Image Debian officielle (mêmes URL et SHA512SUMS que le build Proxmox) ---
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

variable "image_name_prefix" {
  description = "Nom du fichier et de l'image (fixe, sans date). Un build remplace le qcow2 déjà présent de ce nom."
  type        = string
  default     = "injector-debian13"
}

variable "output_directory" {
  description = "Dossier d'écriture du qcow2 et du fichier sha256 (créé par le script d'enveloppe si besoin)."
  type        = string
  default     = ""
}

variable "disk_size" {
  description = "Taille du disque de l'image (suffisante pour mises à jour, Node.js et dépendances Chromium). L'instance cloud peut agrandir le volume au déploiement."
  type        = string
  default     = "10G"
}

variable "accelerator" {
  description = "Accélérateur QEMU : kvm (défaut) ou tcg si /dev/kvm est indisponible (très lent)."
  type        = string
  default     = "kvm"
  validation {
    condition     = contains(["kvm", "tcg", "hvf", "none"], var.accelerator)
    error_message = "The accelerator value must be kvm, tcg, hvf or none."
  }
}

variable "vcpu" {
  type    = number
  default = 2
}

variable "ram_mb" {
  type    = number
  default = 2048
}

variable "ssh_user" {
  description = "Utilisateur créé par le seed NoCloud le temps de la construction (debian : usage des images Debian)."
  type        = string
  default     = "debian"
}

variable "ssh_private_key" {
  description = "Clé privée SSH pour le communicator ; vide = le script d'enveloppe en génère une temporaire."
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "Clé publique correspondante, injectée dans le user-data NoCloud. Fournie par le script d'enveloppe si vide."
  type        = string
  default     = ""
}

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
