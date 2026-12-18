![Infrajector](media/infrajector-banniere.png)

# infrajector

L'outil **infrajector** crée à la demande des injecteurs de charge temporaires pour [nextcloud-user-simulator (NUSim)](https://github.com/aukfood/nextcloud-user-simulator). Une machine de pilotage permanente, sans navigateur, crée N VM injecteurs (Proxmox VE et/ou OVHcloud Public Cloud pour le moment), y lance la campagne NUSim, rapatrie les résultats, puis détruit les VM. Une seule tâche Ansible enchaîne tout (`ansible/full-cycle.yml`), lancée depuis Semaphore ou à la main. L'outil est développé avec l’aide d’assistants IA.

Vocabulaire : un **injecteur** est une VM qui fait tourner des navigateurs simulés ; le **leader** exécute `conductor.sh` et pilote les **followers** par SSH ; une **campagne** est un test nommé `<campaign>`. `<repo>` est le dépôt sur la machine de pilotage (`/srv/data/infrajector` pour Semaphore).

Identifiants et secrets dans l'environnement, valeurs réelles dans `local/` (non versionné). Installation détaillée : [INSTALL.md](INSTALL.md). Dépannage : [TROUBLESHOOT.md](TROUBLESHOOT.md).

## Architecture

![Architecture d'infrajector](media/infrajector-schema.png)

## 1. Cycle d'une campagne

1. **Image** : modèle de VM prêt à cloner, `injector-debian13` (Debian 13, Node.js, dépendances de Chromium, agent invité), construit avec Packer une fois par fournisseur. Chaque injecteur en est une copie ; NUSim et les navigateurs sont installés à chaque campagne. À reconstruire seulement si `packer/` change.
2. **Création** : OpenTofu clone N VM `inj-<campaign>-NN` (un workspace par campagne) et écrit `inventory.json`.
3. **Test** : Ansible installe NUSim, prépare SSH, vérifie les cibles, lance `conductor.sh` et relève la charge (`vmstat`).
4. **Résultats** : rapatriés dans `<repo>/local/results/<campaign>/`, même si le test échoue.
5. **Destruction** : `tofu destroy` du seul workspace de la campagne (sauf `keep_on_failure=true` après un échec).

## 2. Première installation

Machine de pilotage Debian 13 (paquets, OpenTofu, Packer, jeton Proxmox, OVH, NetBird, Semaphore) : [INSTALL.md](INSTALL.md). Ensuite :

```bash
mkdir -p <repo>/local && cd <repo> && cp examples/proxmox.tfvars examples/ovh.tfvars examples/cluster.tfvars examples/multi.yml examples/qemu.pkrvars.hcl local/
```

```bash
cp examples/env-proxmox.example local/env-proxmox && cp examples/env-ovh.example local/env-ovh && chmod 600 local/env-proxmox local/env-ovh
```

| Fichier de `local/` | Contenu |
|---|---|
| `env-proxmox`, `env-ovh` (600) | Identifiants du fournisseur, sourçables sans question (`OS_PASSWORD` inclus pour OVH) |
| `proxmox.tfvars`, `ovh.tfvars` | Taille, réseau, image, clé SSH publique de la machine de pilotage, déposée sur les injecteurs (6.2) |
| `cluster.tfvars` | Plusieurs nœuds Proxmox seulement : nœud du modèle et répartition des injecteurs par nœud (`injector_placements`, 6.2) |
| `multi.yml` | Fournisseurs de la campagne (3.2) |
| `<fournisseur>.pkrvars.hcl` | Variables Packer du build de l'image |
| `scenarios/scenario.json` | Scénario NUSim de la campagne |
| `proxmox-vars.yml`, `ovh-vars.yml` (facultatifs) | Variables Ansible qui remplacent les valeurs par défaut, passées par `-e @fichier` |
| `netbird-setup-key` (600) | Setup key NetBird, seule sur sa ligne |

Créés automatiquement : `results/`, `tofu-state-<fournisseur>/` (état OpenTofu), `images/`. Ne jamais pousser un fichier `env-*` dans Git.

### 2.1 Image d'injecteur

Depuis Semaphore : deux modèles de tâche sur `semaphore/build-image.yml`.

| Modèle | Variables | Résultat |
|---|---|---|
| `build-image-proxmox` | `{"provider": "proxmox"}` | Modèle Proxmox `injector-debian13`, VMID 9100 par défaut (`template_vm_id`) |
| `build-image-ovh` | `{"provider": "ovh"}` | Image privée OVH `injector-debian13` (`image_name`) |

Un build remplace seulement le modèle ou l'image étiquetée `injecteur-image` ; si le VMID ou le nom est pris par autre chose, il s'arrête sans rien supprimer. Journal : `<repo>/local/results/images/build-<fournisseur>-AAAAMMJJ-HHMMSS.log`. Repli OVH : `image_name = "Debian 13"` (image publique).

À la main, pour Proxmox (replis et détails : [INSTALL.md](INSTALL.md), section 5) :

```bash
cd <repo>/packer && ./build-qemu.sh <repo>/local/qemu.pkrvars.hcl && . <repo>/local/env-proxmox && ./import-proxmox.sh <repo>/local/images/injector-debian13.qcow2
```

Vérifier le modèle Proxmox, sur son nœud (nom `injector-debian13`, étiquette `injecteur-image`, `template: 1`) :

```bash
qm config <vmid>
```

Vérifier l'image OVH (`injector-debian13` présente et `active`) :

```bash
. <repo>/local/env-ovh && openstack image list --private
```

## 3. Lancer une campagne depuis Semaphore

### 3.1 Nom de campagne

Le nom se règle dans Semaphore, comme extra var `campaign` du modèle de tâche `semaphore/launch-full-cycle.yml` (équivalent de `-e campaign=<campaign>`), jamais dans un `.tfvars` ni un `*-vars.yml`. Format `^[a-z0-9][a-z0-9-]{1,20}$` : minuscules, chiffres, tirets, 2 à 21 caractères, sans tiret au début. Il nomme les VM (`inj-<campaign>-…`), le workspace OpenTofu et le dossier de résultats.

### 3.2 Extra vars

Exemple (Proxmox + OVH, NetBird) :

```json
{
  "campaign": "<campaign>",
  "run_campaign": true,
  "netbird_enabled": true,
  "netbird_management_url": "<url-netbird>",
  "env_files": [
    "local/env-proxmox",
    "local/env-ovh"
  ],
  "extra_var_files": [
    "local/multi.yml"
  ],
  "extra_cycle_vars": {
    "project_version": "main",
    "max_injectors": 20,
    "max_browsers_per_vm": 1,
    "max_duration": 3600,
    "conductor_delay": 180
  }
}
```

| Variable | Défaut | Rôle |
|---|---|---|
| `campaign` | (obligatoire) | Nom de campagne (3.1) |
| `run_campaign` | `false` | **`true` pour lancer réellement `conductor.sh`** ; sinon préparation seule, sans charge |
| `extra_var_files` | `local/multi.yml` | Fichiers `-e @…` de `full-cycle.yml` ; chaque fichier doit exister sur la VM |
| `extra_cycle_vars` | `{}` | Autres `-e` du cycle (6.1) |
| `keep_on_failure` | `false` | `true` : garder les VM après un échec pour enquêter |
| `git_pull` | `false` | `true` : `git pull --ff-only` avant le cycle |
| `netbird_enabled`, `netbird_management_url` | `false`, vide | NetBird, obligatoire dès 2 fournisseurs : Ansible inscrit chaque injecteur et passe en SSH par les IP NetBird (seul SSH passe, pas de ping). Setup key : `local/netbird-setup-key` ; préparation : [INSTALL.md](INSTALL.md), section 7 |
| `repo_dir`, `env_files`, `injector_ssh_private_key_file`, `cycle_timeout` | `/srv/data/infrajector`, `local/env-proxmox` et `local/env-ovh` (tous deux requis), `~/.ssh/infrajector`, `21600` s | Dépôt, fichiers sourcés et clé de campagne sur la VM, durée max du cycle |

`local/multi.yml` :

```yaml
providers:
  - name: proxmox
    count: 4
    var_files: [local/proxmox.tfvars, local/cluster.tfvars]   # cluster.tfvars : plusieurs nœuds seulement
  - name: ovh
    count: 2
    var_files: [local/ovh.tfvars]
```

- `count` : injecteurs du fournisseur, prioritaire sur `injector_count` des `.tfvars`. Total de 2 à `max_injectors` (défaut 10).
- Le **premier** fournisseur porte le leader. Un seul fournisseur : une seule entrée, avec `count` d'au moins 2.
- `max_browsers_per_vm` vaut pour tous les injecteurs : prendre la limite du plus petit gabarit.

### 3.3 Lancement et suivi

Lancer la tâche dans Semaphore, puis suivre le cycle sur la VM de pilotage :

```bash
tail -f $(ls -t <repo>/local/results/<campaign>/cycle-*.log | head -1)
```

### 3.4 Équivalent en ligne de commande

Une seule campagne à la fois depuis la même machine. Proxmox, un fournisseur :

```bash
. <repo>/local/env-proxmox && cd <repo>/ansible && ansible-playbook full-cycle.yml -e campaign=<campaign> -e '{"tofu_var_files": ["<repo>/local/proxmox.tfvars"]}' -e ansible_ssh_private_key_file=~/.ssh/infrajector
```

OVH seul : `local/env-ovh`, `-e provider=ovh` et `ovh.tfvars`. Plusieurs fournisseurs :

```bash
. <repo>/local/env-proxmox && . <repo>/local/env-ovh && cd <repo>/ansible && ansible-playbook full-cycle.yml -e campaign=<campaign> -e @<repo>/local/multi.yml -e ansible_ssh_private_key_file=~/.ssh/infrajector -e netbird_enabled=true -e netbird_management_url=<url-netbird>
```

En ligne de commande, `run_campaign` vaut `true` par défaut. `-e run_campaign=false` prépare tout sans charge (jusqu'à `conductor.sh --dry-run`) ; `--check` affiche seulement le plan OpenTofu.

## 4. Lire les résultats

Tout est dans `<repo>/local/results/<campaign>/`, rapatrié avant la destruction des VM, même si `conductor.sh` échoue :

| Fichier | Contenu |
|---|---|
| `test-summary.txt` | Bilan du test, aussi affiché dans Semaphore (4.1) |
| `results-<campaign>-*.tgz` | Archive NUSim : `logs/` (leader ; followers dans `logs/<follower>/` ; relevés `vmstat`) et `artifacts/` |
| `cycle-*.log` | Journal complet du cycle lancé depuis Semaphore (création, test, destruction) |
| `full-cycle-*.log` | Journal de la partie test seule |
| `inventory.json` | VM de la campagne : nom, rôle, IP, VMID, nœud (Proxmox) |

```bash
cat <repo>/local/results/<campaign>/test-summary.txt
```

```bash
tar tzf $(ls -t <repo>/local/results/<campaign>/results-<campaign>-*.tgz | head -1)
```

### 4.1 Charge des injecteurs (vmstat)

Sauf `vmstat_enabled=false`, `vmstat` relève toutes les `vmstat_interval` secondes (5 par défaut) le CPU, la mémoire et les entrées-sorties de chaque injecteur. La fin de `test-summary.txt` donne une ligne par injecteur (exemple de forme) :

```text
Charge des injecteurs (vmstat) :
inj-<campaign>-pve-01  CPU libre moy  80 %  min  50 %  steal max   0 %  file max  10  swap 0
inj-<campaign>-ovh-01  CPU libre moy  51 %  min  18 %  steal max  59 %  file max  13  swap 0  à surveiller
```

| Colonne | Sens | À retenir |
|---|---|---|
| CPU libre moy / min | Part de CPU inactive | Proche de 0 : injecteur saturé |
| steal max | CPU repris par l'hyperviseur, fréquent chez un fournisseur cloud | Non vu par le message de saturation de NUSim |
| file max | Processus en attente de CPU | Supérieure au nombre de vCPU : attente CPU |
| swap | Pages échangées | Non nul : manque de RAM |

« à surveiller » s'affiche si le CPU libre minimum est sous 15 % ou si le steal maximum dépasse 20 %. En cas de problème pendant un test, ce bilan dit d'abord si les injecteurs y sont pour quelque chose. Sans relevé, la ligne indique « aucun relevé vmstat ». Détail d'un injecteur :

```bash
tar xzOf $(ls -t <repo>/local/results/<campaign>/results-<campaign>-*.tgz | head -1) --wildcards '*vmstat-<nom-vm>*' | less
```

## 5. En cas d'échec

Journal du cycle, première tâche en échec :

```bash
grep -n -E 'fatal|FAILED|Error' <repo>/local/results/<campaign>/cycle-*.log | tail -n 30
```

Journal NUSim de tous les injecteurs, dans l'archive (erreurs et délais dépassés) :

```bash
tar xzOf $(ls -t <repo>/local/results/<campaign>/results-<campaign>-*.tgz | head -1) --wildcards 'logs/*' | grep -i -E 'timeout|timed out|error'
```

Nettoyer depuis une machine qui a un clone à jour de NUSim, en pointant vers le `scenario.json` de la campagne. Par défaut, supprime **tous** les salons `loadtest-*` et tous les comptes `userNN` ; `--current-only` limite au dernier test.

Si `conductor.sh` a échoué avant le nettoyage, extraire d'abord les fichiers d'état depuis l'archive de la campagne dans `logs/` de NUSim pour rétablir la politique de mots de passe et les aperçus OnlyOffice :

```bash
tar -xzf <repo>/local/results/<campaign>/results-<campaign>-<AAAAMMJJTHHMMSSZ>.tgz logs/password-policy.json logs/office-previews.json
```

Lancer ensuite le nettoyage depuis le dossier NUSim :

```bash
node cleanup.js <repo>/local/scenarios/<scenario>.json
```

### 5.1 Vérifier la destruction

Proxmox (OVH : `tofu/ovh` et `local/tofu-state-ovh`). Rien d'affiché : aucune ressource suivie pour la campagne.

```bash
cd <repo>/tofu/proxmox && tofu init -reconfigure -backend-config=workspace_dir=<repo>/local/tofu-state-proxmox && TF_WORKSPACE=<campaign> tofu state list
```

Contrôle côté fournisseur, sur un nœud Proxmox :

```bash
qm list | grep inj-<campaign>
```

OVH, identifiants chargés (`inj-<campaign>-*` absent) : <!-- à vérifier -->

```bash
openstack server list
```

### 5.2 Destruction manuelle

À faire si des VM restent (`keep_on_failure=true` ou destroy en échec). Si le destroy échoue, `full-cycle.yml` affiche la commande exacte de chaque fournisseur : la reprendre telle quelle (elle porte déjà les `-var` propres au multi-fournisseur). Pour un fournisseur seul, identifiants chargés, après le `tofu init -reconfigure` de 5.1 (même dossier d'état que le cycle, sinon OpenTofu ne voit pas les VM) :

```bash
cd <repo>/tofu/proxmox && TF_WORKSPACE=<campaign> tofu destroy -var campaign=<campaign> -var-file=<repo>/local/proxmox.tfvars
```

Cluster : ajouter `-var-file=<repo>/local/cluster.tfvars` après `proxmox.tfvars`. Pour relancer seulement le test sur des VM gardées (mêmes `-e` que le cycle) :

```bash
cd <repo>/ansible && ansible-playbook run-test.yml -e campaign=<campaign> -e ansible_ssh_private_key_file=~/.ssh/infrajector
```

Un nettoyage ne touche que les ressources de la campagne (VM `inj-*`, images `injecteur-image`). `semaphore/purge-expired.sh` (brouillon) liste les campagnes expirées et, avec `--apply`, les détruit.

Causes et solutions des erreurs courantes (OpenTofu, SSH, image, OVH, NetBird, Semaphore) : [TROUBLESHOOT.md](TROUBLESHOOT.md).

## 6. Référence

### 6.1 Variables du cycle (`-e` ou `extra_cycle_vars`)

Liste complète et défauts : `ansible/group_vars/all.yml`. Sans `providers` : `provider` (`proxmox` ou `ovh`) et `tofu_var_files` (liste JSON de `.tfvars`), comme en 3.4.

| Variable | Défaut | Rôle |
|---|---|---|
| `tofu_state_root` | `<repo>/local/tofu-state` | **Base** du dossier d'état : `<tofu_state_root>-<provider>` |
| `project_version` | `main` | Branche ou commit de NUSim, la même sur tous les injecteurs |
| `max_injectors` | `10` | Plafond du total des `count` (garde-fou) |
| `max_browsers_per_vm` | `2` | Navigateurs max par injecteur (~1 vCPU et 1 à 2 Go chacun) ; au-delà, échec `browser(s) for N PCs` |
| `max_duration` | `3600` | Secondes ; au-delà, arrêt propre de `conductor.sh` |
| `accept_incomplete` | `false` | `true` : code 2 accepté avec avertissement |
| `conductor_delay`, `start_at` | `180`, vide | `--delay` et `--start-at` de `conductor.sh` |
| `nextcloud_target_url`, `hpb_target_url` | vide | Cibles vérifiées par le leader avant le lancement |
| `validate_target_certificates` | `true` | `false` si certificats auto-signés |
| `extra_hosts` | `[]` | Entrées `/etc/hosts` des injecteurs (DNS absent) |
| `vmstat_enabled`, `vmstat_interval` | `true`, `5` | Relevé de charge (4.1) |

### 6.2 Variables des `.tfvars`

`campaign` ne doit jamais y figurer : elle vient de `-e campaign`.

| Variable | Fournisseur | Rôle |
|---|---|---|
| `injector_count`, `expiration` | tous | Nombre de VM (défaut 2) ; date d'expiration `AAAAMMJJ` |
| `ssh_public_key` | tous | Clé publique de la machine de pilotage (celle qui lance Ansible), déposée sur les injecteurs |
| `vcpu`, `ram_mb`, `disk_gb` | Proxmox | Ressources par injecteur (défaut 4 vCPU, 8192 Mio, 30 Go) |
| `proxmox_node`, `template_vm_id`, `disk_datastore`, `network_bridge` | Proxmox | Nœud, VMID du modèle (défaut 9100), stockage, pont réseau |
| `ipv4_network`, `ipv4_first_host` | Proxmox | Bloc d'adresses : injecteur i = `ipv4_first_host` + i |
| `ipv4_gateway`, `dns_servers` | Proxmox | **À renseigner** : la valeur d'exemple n'est pas la vraie |
| `flavor` | OVH | Gabarit (défaut `d2-8` : 4 vCPU, 8 Go) ; adapter `max_browsers_per_vm` |
| `image_name`, `network` | OVH | Image Packer ; réseau public `Ext-Net` (une IPv4 publique par instance) |
| `pool_id`, `vm_id_range` | Proxmox | Facultatifs : jeton limité à un pool ; plage de VMID réservée aux injecteurs |

OVH :
- ne pas passer de `proxmox-vars.yml` (IP privées injoignables depuis OVH) ;
- groupe de sécurité `default` ouvert : le restreindre avec `security_groups` ; `openstack_tags = false` si l'API refuse les tags ;
- projet à plusieurs réseaux : `network_id` obligatoire pour `packer/ovh/`.

Cluster Proxmox (un injecteur par nœud) : `examples/cluster.tfvars`, à passer après `proxmox.tfvars` dans `var_files` ; la somme des `count` des `injector_placements` doit atteindre le `count` Proxmox de `multi.yml`.

### 6.3 Statut des fonctions

| Fonction | Statut |
|---|---|
| Cycle complet Proxmox (`full-cycle.yml`) | testé |
| Cycle OVH | testé |
| Multi-fournisseur Proxmox + OVH avec NetBird (`providers`) | testé |
| Image QEMU, import Proxmox, import OpenStack, replis `packer/proxmox/` et `packer/ovh/` | testé |
| Lancement et construction d'image depuis Semaphore | testé |
| VM de pilotage (`ansible/control-node.yml`) | testé |
| Relevé `vmstat` | testé |
| Résumé `vmstat` dans `test-summary.txt` | testé |
| Un injecteur par nœud de cluster (`injector_placements`) | testé |
| `semaphore/purge-expired.sh` | brouillon |
| Secrets dans Passbolt (au lieu de `local/env-*`) | prévu, non implémenté |
