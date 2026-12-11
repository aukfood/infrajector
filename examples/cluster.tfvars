# Complément de proxmox.tfvars : injecteurs répartis sur plusieurs nœuds (valeurs fictives).
# À copier vers local/cluster.tfvars et adapter. Ne contient que le placement :
# le reste (tailles, pool, VMID du modèle, stockage, clé SSH, DNS, adresses) vient
# de proxmox.tfvars, à passer AVANT ce fichier :
#   multi.yml : var_files: [local/proxmox.tfvars, local/cluster.tfvars]
# Nombre de VM : count dans multi.yml (ou injector_count hors multi), au plus
# la somme des count ci-dessous (count absent = 1), dans l'ordre (leader en premier).
# Ne pas répéter ici les variables de proxmox.tfvars : celles d'ici l'emportent.

# Nœud qui héberge le modèle unique, pour un clone inter-nœuds (stockage partagé,
# ex. Ceph). À omettre si chaque nœud a son propre modèle (template_vm_id par
# placement, VMID distincts dans le cluster).
template_node = "pve1"

# Adresses : bloc ipv4_network / ipv4_first_host de proxmox.tfvars (sinon
# ipv4_addresses), attribuées dans l'ordre ; passerelle : ipv4_gateway.
# proxmox_node et vlan_id de proxmox.tfvars sont ignorés ici.
injector_placements = [
  {
    node    = "pve1"
    vlan_id = 101               # optionnel : défaut vlan_id de proxmox.tfvars
    bridge  = "vmbr0"           # optionnel : défaut network_bridge
    count   = 2                 # optionnel : nombre de VM sur ce nœud (défaut 1)
    # template_vm_id = 9100     # optionnel : défaut template_vm_id
    # datastore      = "<STORAGE>" # optionnel : défaut disk_datastore
  },
  {
    node    = "pve2"
    vlan_id = 101
    bridge  = "vmbr0"
    count   = 2
    # Seulement si ce nœud est sur un autre réseau, et avec count = 1 :
    # ipv4    = "203.0.113.50/24"
    # gateway = "203.0.113.1"
  },
]
