# Variables de l'image OVH. Valeurs d'exemple uniquement ; valeurs réelles dans
# local/ovh.pkrvars.hcl (copie de examples/ovh.pkrvars.hcl). Aucun identifiant ici.

variable "region" {
  description = "Région OpenStack (ex. GRA9). Vide = variable d'environnement OS_REGION_NAME."
  type        = string
  default     = ""
}

variable "source_image" {
  description = "Nom de l'image de départ (image publique OVH)."
  type        = string
  default     = "Debian 13"
}

variable "flavor" {
  description = "Gabarit (flavor) de l'instance de construction. d2-4 = 2 vCPU, 4 Go, 50 Go."
  type        = string
  default     = "d2-4"
}

variable "network_id" {
  description = "UUID du réseau Ext-Net de la région (openstack network list). Obligatoire si le projet a plusieurs réseaux, sinon erreur 409 « Multiple possible networks found ». Vide = réseau choisi par Nova (le seul du projet)."
  type        = string
  default     = ""
}

variable "security_groups" {
  description = "Groupes de sécurité de l'instance de construction (SSH entrant nécessaire)."
  type        = list(string)
  default     = ["default"]
}

variable "image_name" {
  description = "Nom publié de l'image modèle d'injecteur (fixe, sans date). Un build réussit remplace l'éventuelle image privée déjà présente de ce nom, uniquement si elle porte l'étiquette injecteur-image (voir packer/ovh/build.sh)."
  type        = string
  default     = "injector-debian13"
}

variable "image_name_prefix" {
  description = "Ancien préfixe (une date y était ajoutée). Conservé pour les pkrvars existants, ignoré au profit de image_name."
  type        = string
  default     = "injector-debian13"
}

variable "ssh_user" {
  description = "Utilisateur par défaut de l'image Debian d'OVH."
  type        = string
  default     = "debian"
}

# --- Contenu de l'image (mêmes valeurs que ../proxmox/variables.pkr.hcl) ---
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
  description = "Version de playwright pour « install-deps » (paquets système seuls)."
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
