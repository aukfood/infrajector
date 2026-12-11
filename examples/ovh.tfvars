# OVH Public Cloud (tofu/ovh). À copier vers local/ovh.tfvars.
# Identifiants : PAS ici, dans l'environnement (local/env-ovh, voir examples/env-ovh.example).
# Campagne : -e campaign=test01 (ne pas la fixer ici, elle serait prioritaire).
injector_count = 2 # 2 injecteurs (leader + 1 follower)
expiration     = "AAAAMMJJ"
access_mode    = "ssh_direct" # seule valeur possible

# region = "GRA9"                 # sinon OS_REGION_NAME
# Adapter max_browsers_per_vm côté Ansible (défaut 2, voir examples/ovh-vars.yml).
flavor = "d2-8"  # gabarit OVH (défaut d2-8 : 4 vCPU / 8 Go). La RAM et les vCPU viennent du gabarit.
image_name = "injector-debian13" # image Packer (nom fixe) ; repli : "Debian 13" (image publique OVH)
network    = "Ext-Net"   # réseau public OVH, une IPv4 publique par instance
# security_groups = ["default"]  # le groupe « default » d'OVH laisse tout passer
# openstack_tags   = false        # si l'API refuse les tags (les métadonnées restent)

username       = "injector" # même valeur que « username » côté Ansible
ssh_public_key = "ssh-ed25519 AAAA... test-injecteurs"
# results_dir  = "/home/<UTILISATEUR>/infrajector/local/results" # défaut : local/results du dépôt
