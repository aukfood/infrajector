# Image Packer pour OVH Public Cloud (packer/ovh). Placeholders uniquement.
# À copier vers local/ovh.pkrvars.hcl. Identifiants : environnement OS_* (local/env-ovh).
# region      = "GRA9"          # sinon OS_REGION_NAME
source_image = "Debian 13"     # image publique OVH de départ
flavor      = "d2-4"          # instance de construction (2 vCPU, 4 Go)
# Obligatoire si le projet a plusieurs réseaux (erreur 409 « Multiple possible
# networks found »). UUID d'Ext-Net de la région, à lire avec :
#   openstack network list
# network_id = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
# image_name = "injector-debian13"   # nom publié, fixe ; une image privée déjà présente de ce nom et étiquetée injecteur-image est remplacée
# playwright_version = "1.64.1"
# install_netbird = false   # défaut true : agent NetBird non inscrit (Ansible, netbird_enabled)
