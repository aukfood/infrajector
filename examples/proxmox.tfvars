# Test minimal : 2 VM, SSH direct par clé, sans Semaphore. Valeurs à adapter.
# Campagne : -e campaign=test01 (ne pas la fixer ici, elle serait prioritaire).
vcpu           = 4      # vCPU par injecteur (défaut 4)
ram_mb         = 8192   # RAM en Mio par injecteur (défaut 8192, soit 8 Go)
disk_gb        = 30     # disque en Go par injecteur (défaut 30)
injector_count = 2
expiration     = "AAAAMMJJ"
access_mode    = "ssh_direct" # seule valeur possible

proxmox_node   = "pve1" # nom du nœud
# template_node = "pve2" # nœud du modèle s'il diffère (clone inter-nœuds, stockage partagé)
# proxmox_insecure = true # certificat auto-signé
template_vm_id = 9100   # VMID de l'image Packer (repli : un modèle existant, VMID au choix)
# Jeton limité à un pool : VM créées dans ce pool (le modèle doit y être aussi).
# pool_id     = "<POOL>"
# VMID des injecteurs tirés par tofu dans une plage, tous différents, bornes incluses
# (défaut : VMID libre suivant de Proxmox). Garder une plage large réservée aux
# injecteurs : un VMID déjà pris par une autre VM du cluster fait échouer le clone.
# vm_id_range = { start = 9200, end = 9999 }
# Un injecteur par nœud / VLAN : ajouter examples/cluster.tfvars après ce fichier.
# Laisser cette liste absente (défaut vide) pour un Proxmox à un nœud.
disk_datastore = "local-lvm" # <STORAGE> : disques et lecteur cloud-init
network_bridge = "vmbr0"     # <BRIDGE>
# vlan_id         = 20

# Adresses des injecteurs : un bloc (calculé selon injector_count), sinon la liste.
ipv4_network    = "192.0.2.0/24" # adresses à partir de ipv4_first_host, distinctes de build_ipv4 (.49)
ipv4_first_host = 50            # 1re adresse : 192.0.2.50, puis .51, .52...
# ipv4_addresses = ["192.0.2.50/24", "192.0.2.51/24"] # alternative : une IP libre par injecteur (ignorée si ipv4_network est renseigné)
ipv4_gateway   = "192.0.2.1"
dns_servers    = ["192.0.2.53"]

username       = "injector"
ssh_public_key = "ssh-ed25519 AAAA... test-injecteurs"
# results_dir  = "/home/<UTILISATEUR>/infrajector/local/results" # défaut : local/results du dépôt
# Petit hôte de test : baisser vcpu, ram_mb et disk_gb (ex. 2, 3072, 20).
