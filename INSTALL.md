# Installation : infrajector

Cette page décrit comment installer l'outil. L'usage (lancement, résultats, échecs, variables, statut) est dans le [README.md](README.md). En cas de problème : [TROUBLESHOOT.md](TROUBLESHOOT.md).

Exemple de machine : PC ou VM de pilotage sous Debian 13 en ligne de commande, avec un accès réseau aux API Proxmox et/ou OVH (aucun navigateur nécessaire : les navigateurs tournent sur les injecteurs).

## 1. Récupérer le projet

```bash
sudo apt-get update
sudo apt-get install -y git curl ca-certificates ansible-core jq rsync openssh-client python3

git clone https://github.com/aukfood/infrajector.git infrajector
cd infrajector
```

Les points d'entrée sont `packer/build-qemu.sh` (image), `packer/import-proxmox.sh` et `packer/import-openstack.sh` (import de l'image), et `ansible/full-cycle.yml` (création, campagne, destruction). Les fichiers à copier dans `local/` sont dans `examples/`.

Les commandes de cette page supposent le dépôt dans `~/infrajector` et la clé SSH de campagne dans `~/.ssh/infrajector` (sans phrase de passe). Valeurs d'exemple uniquement (example.org, 192.0.2.x).

Pour construire l'image (`build-qemu.sh`), installer aussi QEMU et de quoi créer le CD cloud-init, et donner au compte l'accès à `/dev/kvm` (puis se reconnecter) :

```bash
sudo apt-get install -y qemu-system-x86 qemu-utils xorriso
sudo gpasswd -a "$USER" kvm
```

Pour OVH ou un autre OpenStack (`import-openstack.sh`), installer aussi le client OpenStack :

```bash
sudo apt-get install -y python3-openstackclient
```

## 2. OpenTofu, Packer et collection Ansible

OpenTofu et Packer ne sont pas dans les dépôts Debian : ajouter leurs dépôts APT officiels (détails : [l'installation d'OpenTofu](https://opentofu.org/docs/intro/install/deb/) et [l'installation de Packer](https://developer.hashicorp.com/packer/install)). Sur une VM de pilotage Debian 13, `ansible/control-node.yml` installe tous les paquets de cette page avec ces deux dépôts (clés vérifiées) et crée les dossiers de `local/` ; pour construire l'image, la VM doit avoir la virtualisation imbriquée (CPU `host`).

```bash
# Clés et dépôts officiels OpenTofu et HashiCorp (Packer)
sudo apt-get install -y gpg
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://packages.opentofu.org/opentofu/tofu/gpgkey | sudo tee /etc/apt/keyrings/opentofu.asc >/dev/null
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo tee /etc/apt/keyrings/hashicorp.asc >/dev/null
gpg --show-keys /etc/apt/keyrings/opentofu.asc /etc/apt/keyrings/hashicorp.asc   # comparer les empreintes avec control-node.yml
echo "deb [signed-by=/etc/apt/keyrings/opentofu.asc] https://packages.opentofu.org/opentofu/tofu/any/ any main" | sudo tee /etc/apt/sources.list.d/opentofu.list
echo "deb [signed-by=/etc/apt/keyrings/hashicorp.asc] https://apt.releases.hashicorp.com $(. /etc/os-release && echo "$VERSION_CODENAME") main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt-get update && sudo apt-get install -y tofu packer

tofu version && packer version
cd ~/infrajector/ansible && ansible-galaxy collection install -r requirements.yml   # community.general
```

## 3. Données locales (`local/`)

Non versionné (`.gitignore`).

| Fichier | Rôle | Copie de |
|---|---|---|
| `env-proxmox` (600) | `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_API_TOKEN`, `PVE_*` (import) | `examples/env-proxmox.example` |
| `proxmox.tfvars` | Valeurs OpenTofu Proxmox | `examples/` |
| `proxmox-vars.yml` (facultatif) | Variables Ansible qui remplacent les valeurs par défaut (cibles, NetBird) ; défauts dans `ansible/group_vars/all.yml` | `examples/` |
| `env-ovh` (600), `ovh.tfvars` | OVH (section 6) | `examples/` |
| `ovh-vars.yml` (facultatif) | Variables Ansible OVH qui remplacent les valeurs par défaut (`max_browsers_per_vm` pour le gabarit, cibles) | `examples/` |
| `qemu.pkrvars.hcl` ; `proxmox.pkrvars.hcl`, `ovh.pkrvars.hcl` | Build QEMU ; replis Packer | `examples/` |
| `images/` | qcow2 produits par `build-qemu.sh` | - |
| `tofu-state-proxmox/`, `tofu-state-ovh/` | État OpenTofu (`<tofu_state_root>-<fournisseur>`) | - |
| `scenarios/`, `media/`, `results/` | Scénarios, médias, résultats et journaux | - |
| `netbird-setup-key` (600) | Setup key NetBird, seule sur une ligne (section 7) | - |
| `multi.yml` | Fournisseurs d'une campagne multi-fournisseur ([README.md](README.md), section 3.2) | `examples/multi.yml` |

```bash
mkdir -p ~/infrajector/local && cd ~/infrajector
cp examples/env-proxmox.example local/env-proxmox && chmod 600 local/env-proxmox
cp examples/proxmox.tfvars examples/qemu.pkrvars.hcl local/
# Facultatif : cp examples/proxmox-vars.yml local/ (cibles, NetBird ; défauts dans ansible/group_vars/all.yml)
# Adapter : URL et jeton, ssh_public_key (chemins : local/ par défaut).
```

Laisser `TF_WORKSPACE` non défini : `full-cycle.yml` fixe le workspace (= campagne).

## 4. Proxmox : utilisateur, rôles, jeton

Sur un nœud, en root, Proxmox 8.4+. Le jeton `tofu@pve!infrajector` sert à OpenTofu et au repli `packer/proxmox/`.

```bash
pveum user add tofu@pve
pveum role add InfrajectorTofu --privs "Datastore.AllocateSpace,Datastore.Audit,SDN.Use,Sys.Audit,VM.Allocate,VM.Audit,VM.Clone,VM.Config.CDROM,VM.Config.CPU,VM.Config.Cloudinit,VM.Config.Disk,VM.Config.HWType,VM.Config.Memory,VM.Config.Network,VM.Config.Options,VM.GuestAgent.Audit,VM.PowerMgmt"
pveum acl modify / --roles InfrajectorTofu --users tofu@pve
pveum user token add tofu@pve infrajector --privsep 0
# Repli packer/proxmox/ seulement (download-url) :
pvesm set local --content <contenu actuel>,import
pveum role add InfrajectorImage --privs "Datastore.AllocateTemplate,Datastore.Audit"
pveum acl modify /storage/local --roles InfrajectorImage --users tofu@pve --tokens 'tofu@pve!infrajector'
pveum role add InfrajectorNetwork --privs "Sys.AccessNetwork"
pveum acl modify /nodes/<NODE> --roles InfrajectorNetwork --users tofu@pve --tokens 'tofu@pve!infrajector'
pveum user token permissions tofu@pve infrajector --path /   # contrôle
```

`privsep 0` : le jeton hérite des droits de `tofu@pve`. Plus strict : `--privsep 1` et `InfrajectorTofu` posé aussi sur le jeton (`--tokens`). Choix non tranché pour la production.

**Jeton limité à un pool** (aucun droit sur `/`) : poser le rôle sur chaque objet au lieu de `/`.

```bash
pveum acl modify /pool/<POOL> --roles InfrajectorTofu,PVEPoolUser --users tofu@pve   # VM et modèle ; Pool.Audit
pveum acl modify /storage/<STORAGE> --roles InfrajectorTofu --users tofu@pve         # disques, cloud-init
pveum acl modify /sdn/zones/localnetwork/<BRIDGE> --roles InfrajectorTofu --users tofu@pve  # ou .../<BRIDGE>/<VLAN>
pveum acl modify /nodes/<NODE> --roles InfrajectorTofu --users tofu@pve
```

Puis renseigner `pool_id` (`local/proxmox.tfvars`) et `pool` (`local/proxmox.pkrvars.hcl`) : VM, modèle et base temporaire doivent être dans le pool, sinon refus. `Pool.Audit` évite qu'OpenTofu voie un changement de pool à chaque plan. Proxmox 8 : `VM.Monitor` au lieu de `VM.GuestAgent.Audit`. Build `packer/proxmox/` : ajouter les droits « download-url » ci-dessus sur un stockage fichier (répertoire, NFS, CephFS) ; un stockage RBD ou LVM ne peut pas recevoir l'image.

## 5. Image

Contenu commun (`packer/scripts/provision.sh`) : Debian 13 à jour, qemu-guest-agent, Node.js NodeSource (`nodejs_major_version`, défaut 22), dépendances système de Chromium, agent NetBird (`install_netbird`, défaut `true` : dépôt APT officiel, clé vérifiée, service désactivé, jamais inscrit), puis nettoyage cloud-init / machine-id / clés d'hôte / configuration NetBird. Le simulateur et les navigateurs Playwright sont installés par Ansible à chaque campagne.

### 5.1 qcow2 commun (chemin principal)

```bash
cd ~/infrajector/packer
./build-qemu.sh --validate $HOME/infrajector/local/qemu.pkrvars.hcl
./build-qemu.sh $HOME/infrajector/local/qemu.pkrvars.hcl     # --raw : aussi un .raw ; --tcg : sans KVM (très lent)
```

Résultat : `local/images/injector-debian13.qcow2` + `.sha256` (`packer/qemu/output/` sans `local/`). Un build remplace le fichier déjà présent.

### 5.2 Import Proxmox

Le script se connecte en SSH au nœud `PVE_SSH_HOST` (= `PVE_NODE`, compte autorisé à `qm` et `pvesh`), vérifie le sha256, crée la VM (`import-from`, cloud-init, agent), l'étiquette `template;injecteur-image;packer` et la convertit en modèle. Variables : `examples/env-proxmox.example`.

```bash
source ~/infrajector/local/env-proxmox && cd ~/infrajector/packer
./import-proxmox.sh --dry-run $HOME/infrajector/local/images/injector-debian13.qcow2
./import-proxmox.sh $HOME/infrajector/local/images/injector-debian13.qcow2
```

Refuse un VMID existant ; `--replace-previous` ne remplace qu'un modèle étiqueté `injecteur-image`. VMID autre que 9100 : `template_vm_id` dans `local/proxmox.tfvars`. Cluster : une fois par nœud (`--ssh-host`, `--node`, `--vmid`, `--name` uniques), puis `template_vm_id` par placement (`examples/cluster.tfvars`).

### 5.3 Import OpenStack (OVH, IONOS…)

```bash
source ~/infrajector/local/env-ovh && cd ~/infrajector/packer
./import-openstack.sh $HOME/infrajector/local/images/injector-debian13.qcow2
```

Puis `image_name = "injector-debian13"` dans `local/ovh.tfvars` (déjà le nom par défaut du fichier importé). Refuse un nom existant ; `--replace-previous` remplace l'image privée de ce nom étiquetée `injecteur-image`, et peut aussi supprimer d'anciennes images datées du même préfixe. Scaleway (import S3) : non implémenté.

### 5.4 Replis

**Build direct sur Proxmox** (`packer/proxmox/`, API seule, seul chemin sans SSH sur le nœud) : `base-proxmox.sh` fait télécharger l'image Debian par Proxmox (base temporaire 9099, étiquette `packer-base`), Packer la clone en modèle 9100, puis la base est supprimée. `build_ipv4` : IP fixe hors plage des injecteurs (ex. `192.0.2.49/24`).

```bash
source ~/infrajector/local/env-proxmox
cp ~/infrajector/examples/proxmox.pkrvars.hcl ~/infrajector/local/
cd ~/infrajector/packer/proxmox && packer init .
./build.sh --validate $HOME/infrajector/local/proxmox.pkrvars.hcl
./build.sh $HOME/infrajector/local/proxmox.pkrvars.hcl            # base, injector, cleanup
# ./build.sh --replace-previous $HOME/infrajector/local/proxmox.pkrvars.hcl   # reconstruire le modèle 9100
# Cloner un modèle existant au lieu de la base temporaire :
packer build -var-file=$HOME/infrajector/local/proxmox.pkrvars.hcl \
  -var base_vm_id=<VMID> -var temporary_base=false -only='injector.*' .
```

Toujours passer par `./build.sh` (sans `-only`, les trois builds partent en parallèle). Cache : `pvesm list local --content import`, puis `pvesm free local:import/<fichier>`. Nom du modèle fixe `injector-debian13` (`image_name`) ; OpenTofu le retrouve par son VMID (`image_vm_id`, `template_vm_id`).

**Build direct chez OVH** (`packer/ovh/`, passer par `./build.sh`) :

```bash
source ~/infrajector/local/env-ovh
cp ~/infrajector/examples/ovh.pkrvars.hcl ~/infrajector/local/
cd ~/infrajector/packer/ovh && packer init .
./build.sh --validate $HOME/infrajector/local/ovh.pkrvars.hcl
./build.sh $HOME/infrajector/local/ovh.pkrvars.hcl
```

Nom publié fixe `injector-debian13` (`image_name`). Packer construit sous un nom temporaire ; après un build réussi, l'ancienne image privée de ce nom étiquetée `injecteur-image` est remplacée. Une image publique, ou privée sans cette étiquette, n'est jamais touchée.

### 5.5 Reconstruction

Même VMID ou même nom : `./build.sh --replace-previous` (Proxmox) ou `./build.sh` (OVH) remplace uniquement le modèle ou l'image privée portant l'étiquette `injecteur-image`. S'il s'agit d'une autre VM ou d'une autre image, le script s'arrête et ne supprime rien. Jamais `packer build -force`. Autre VMID : `-var image_vm_id=9101` et `template_vm_id` dans les tfvars.

## 6. OVH Public Cloud : préparation

Identifiants : uniquement les `OS_*` du fichier openrc d'OVH, dans `local/env-ovh` (mot de passe demandé au `source`). Rien de secret dans les `.tfvars`.

```bash
cd ~/infrajector
cp examples/env-ovh.example local/env-ovh && chmod 600 local/env-ovh
cp examples/ovh.tfvars local/
# Facultatif : cp examples/ovh-vars.yml local/ (max_browsers_per_vm pour le gabarit, cibles)
# Adapter : valeurs openrc (sans mot de passe), ssh_public_key, image_name.
source local/env-ovh
cd tofu/ovh && tofu init     # état dans local/tofu-state-ovh
TF_WORKSPACE=test01 tofu plan -var campaign=test01 -var-file=$HOME/infrajector/local/ovh.tfvars    # 4 créations attendues
```

Lancement et précautions : [README.md](README.md), sections 3.4 et 6.2.

## 7. NetBird (optionnel)

Prérequis côté NetBird (administrateur) :

- setup key réutilisable et ephemeral, qui place les pairs dans le groupe des injecteurs ;
- machine de pilotage déjà pair NetBird ;
- règles : SSH (22) de la machine de pilotage vers les injecteurs et entre injecteurs.

Sur la machine de pilotage :

```bash
cd ~/infrajector
install -m 600 /dev/null local/netbird-setup-key
nano local/netbird-setup-key        # coller la setup key seule, sans autre texte
```

Puis passer `netbird_enabled=true` et `netbird_management_url` (URL du serveur de management, ex. `https://netbird.example.net`) en `-e`, ou les poser dans un `*-vars.yml` facultatif. L'image modèle d'injecteur doit contenir l'agent : la reconstruire si elle est antérieure à `install_netbird` (section 5). Lancement : [README.md](README.md), section 3.2 (NetBird).

Contrôler un injecteur à la main (IP NetBird affichée par le playbook) :

```bash
ssh -i ~/.ssh/infrajector -o UserKnownHostsFile=/tmp/known_hosts_campaign injector@<IP_NETBIRD> 'sudo netbird status'
```

## 8. Semaphore (lancement sur la VM de pilotage)

Semaphore ne lance pas le cycle en local : il se connecte à la VM de pilotage par SSH (bot Teleport) et y exécute `full-cycle.yml`. Les identifiants (`local/env-proxmox`, `local/env-ovh`) restent sur la VM, sourcés au lancement, et ne transitent pas par Semaphore.

Prérequis sur la VM : dépôt déjà présent (`/srv/data/infrajector` par défaut), dossier `local/` en place, fichiers `env-*` sourçables sans question (`OS_PASSWORD` déjà défini dans `local/env-ovh`, mode 600). Playbooks : `semaphore/launch-full-cycle.yml` (cycle) et `semaphore/build-image.yml` (image, section 8.5). Inventaire d'exemple : `examples/semaphore-inventory.ini.example`.

### 8.1 Clé de déploiement (dépôt privé)

1. Créer une paire de clés dédiée, uniquement pour la lecture du dépôt : `ssh-keygen -t ed25519 -f ~/.ssh/semaphore-infrajector -N ""`
2. Dans GitHub (dépôt infrajector) : Settings → Deploy keys → Add deploy key : coller le contenu de `~/.ssh/semaphore-infrajector.pub`, sans droits d'écriture.
3. Dans Semaphore : Key Store → ajouter cette clé **privée** (type SSH). On peut ensuite supprimer le fichier privé local : Semaphore l'a déjà.

### 8.2 Dépôt

Créer un dépôt Semaphore avec l'URL SSH `git@github.com:aukfood/infrajector.git` et la clé du Key Store.

### 8.3 Inventaire

Créer un inventaire statique d'après `examples/semaphore-inventory.ini.example` : un seul groupe `infrajector`, un seul hôte. Y renseigner (dans Semaphore, pas dans Git) :

- l'alias SSH du nœud dans la config Teleport (`ansible_host`) ;
- le compte de connexion (`ansible_user`, `sysadmin` côté Aukfood) ;
- `ansible_ssh_common_args='-F /opt/machine-id/ssh_config'` (config SSH du bot sur le serveur Semaphore ; ajuster le chemin si besoin).

Pas de clé SSH dans cet inventaire : le certificat est fourni par le bot Teleport. Ne pas y mettre `ansible_ssh_private_key_file` (cette variable servirait à la connexion Semaphore → VM et casserait Teleport). La clé de campagne (`~/.ssh/infrajector` sur la VM) est passée seulement au `full-cycle.yml` intérieur.

### 8.4 Modèle de tâche

- Playbook : `semaphore/launch-full-cycle.yml`
- Inventaire et dépôt : ceux des sections 8.2 et 8.3
- Ne pas définir `ANSIBLE_CONFIG` : `ansible/ansible.cfg` est conçu pour les injecteurs, pas pour le SSH Teleport.

Extra vars (exemple, à adapter) :

```yaml
campaign: test01
run_campaign: false
netbird_enabled: true
netbird_management_url: https://netbird.example.net
extra_var_files:
  - local/multi.yml
```

| Variable | Défaut | Rôle |
|---|---|---|
| `campaign` | (obligatoire) | Identifiant, même format que `full-cycle.yml` |
| `run_campaign` | `false` | `true` pour lancer réellement `conductor.sh` |
| `repo_dir` | `/srv/data/infrajector` | Dépôt sur la VM de pilotage |
| `env_files` | `local/env-proxmox`, `local/env-ovh` | Fichiers sourcés sur la VM |
| `extra_var_files` | `local/multi.yml` | Fichiers `-e @…` passés à `full-cycle.yml` |
| `netbird_enabled` | `false` | Comme pour un lancement à la main |
| `netbird_management_url` | vide | Obligatoire si `netbird_enabled=true` |
| `injector_ssh_private_key_file` | `~/.ssh/infrajector` | Clé de campagne **sur la VM** |
| `git_pull` | `false` | `true` : `git pull --ff-only` avant le cycle |
| `keep_on_failure` | `false` | Passé à `full-cycle.yml` |
| `cycle_timeout` | `21600` | Durée max du cycle, en secondes |
| `cycle_poll` | `15` | Intervalle de suivi, en secondes |
| `extra_cycle_vars` | `{}` | Autres `-e` transmis à `full-cycle.yml` |

Suivi sur la VM : journal complet du cycle `local/results/<campaign>/cycle-*.log` (création, test, suppression), en direct avec `tail -f` ; partie test seule : `full-cycle-*.log`.

### 8.5 Image modèle d'injecteur (Packer)

`semaphore/build-image.yml` construit l'image modèle d'injecteur sur la VM de pilotage (même inventaire et même connexion que le cycle). Prérequis sur la VM : `packer`, `jq`, le client `openstack` pour OVH, `local/<fournisseur>.pkrvars.hcl` (copie de `examples/`), `local/env-<fournisseur>` sourçable sans question. Créer deux modèles de tâche, un groupe de variables chacun :

| Modèle | Playbook | Groupe de variables |
|---|---|---|
| `build-image-proxmox` | `semaphore/build-image.yml` | `{"provider": "proxmox"}` |
| `build-image-ovh` | `semaphore/build-image.yml` | `{"provider": "ovh"}` |

| Variable | Défaut | Rôle |
|---|---|---|
| `provider` | (obligatoire) | `proxmox` ou `ovh` (QEMU : voir section 5.1) |
| `repo_dir` | `/srv/data/infrajector` | Dépôt sur la VM de pilotage |
| `env_files` | `local/env-<provider>` | Fichiers sourcés sur la VM |
| `pkrvars_file` | `local/<provider>.pkrvars.hcl` | Variables Packer |
| `build_timeout` | `3600` | Durée max du build, en secondes |

Journal : `local/results/images/build-<provider>-AAAAMMJJ-HHMMSS.log` sur la VM. Proxmox : le playbook lance `packer/proxmox/build.sh --replace-previous` ; le modèle s'appelle `injector-debian13` (`image_name`) et garde son VMID (`image_vm_id`, `template_vm_id` d'OpenTofu), donc rien à mettre à jour. Si ce VMID est déjà le modèle étiqueté `injecteur-image`, il est remplacé ; s'il est pris par autre chose, le playbook s'arrête (section 5.5). OVH : le playbook lance `packer/ovh/build.sh` ; le nom publié est `injector-debian13` (`image_name` dans `local/ovh.tfvars`).
