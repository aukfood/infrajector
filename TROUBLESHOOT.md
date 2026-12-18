# Dépannage : infrajector

Ouvrir le journal `<results_dir>/<campaign>/full-cycle-*.log` et chercher la **première** tâche en échec (`FAILED` ou `fatal`), puis l'archive `results-*.tgz` (journaux du leader et des followers, relevés `vmstat` de la charge de chaque injecteur). Les lignes utiles du test (échecs, bilans) figurent aussi dans la sortie Ansible et Semaphore, et dans `test-summary.txt` (sans ouvrir l'archive), qui contient aussi le résumé de la charge des injecteurs (vmstat), une ligne par injecteur. Pour garder les VM et enquêter, relancer avec `-e keep_on_failure=true`. Voir aussi [README.md](README.md) et [INSTALL.md](INSTALL.md).

## Cycle complet

| Symptôme | Cause | Solution |
|---|---|---|
| `Invalid campaign, provider ... or TF_WORKSPACE differs` | Nom de campagne invalide, `TF_WORKSPACE` défini, ou `tofu_var_files` mal écrit. | Nom en minuscules, chiffres et tirets (2 à 21 caractères). `unset TF_WORKSPACE`. Passer `tofu_var_files` en liste JSON. |
| VM nommées `inj-<autre>-…` au lieu de `-e campaign` | `campaign` présent dans un `.tfvars`, ou dans un `-e @fichier` placé après `-e campaign`. | Retirer `campaign` des fichiers locaux. La campagne vient de `-e campaign` (à placer après les `-e @fichier` si besoin). |
| `Currently selected workspace "…" does not exist` | `tofu init` avec un workspace de campagne pas encore créé (backend déjà initialisé). | Le playbook le crée tout seul. À la main : `TF_WORKSPACE=default tofu init -reconfigure -backend-config=workspace_dir=<dossier>`, puis `tofu workspace new <campaign>`. |
| `missing environment variables` | Identifiants du fournisseur non chargés. | Sourcer `local/env-proxmox` ou `local/env-ovh` dans le même terminal. |
| OpenTofu ne voit pas les VM existantes | Autre dossier d'état que lors de la création. | Reprendre le même `tofu_state_root` : l'état est dans `<tofu_state_root>-<provider>`. |
| Échec juste avant `conductor.sh` (vérification des cibles) | `nextcloud_target_url` ou `hpb_target_url` injoignable depuis le leader : DNS absent ou certificat auto-signé. | Tester l'URL depuis le leader. Sans DNS : `extra_hosts`. Certificat auto-signé : `validate_target_certificates=false`. |
| `browser(s) for N PCs` | Scénario trop gros pour `max_browsers_per_vm`. | Réduire le scénario, ou plus d'injecteurs ou de ressources. Défaut 2 navigateurs par VM ; adapter à la taille de la VM. |
| `WARNING: ... media was not copied` | `media_source_dir` absent sur la machine Ansible. | Créer le dossier et y mettre les médias. |
| VM encore présentes après un échec | Normal avec `keep_on_failure=true`. | Lancer la commande de destruction affichée par le playbook. |
| VM sans réseau | `ipv4_gateway` laissé à la valeur d'exemple. | Mettre la vraie passerelle dans `local/proxmox.tfvars`. |
| `No IPv4 address for every injector` | Bloc d'adresses trop court ou `ipv4_addresses` incomplet. | Vérifier `ipv4_network` et `ipv4_first_host`, ou compléter la liste. |
| `injector_placements: at least injector_count entries (sum of count)` | Somme des `count` des placements inférieure au nombre d'injecteurs Proxmox. | Augmenter les `count` des placements ou baisser celui de `multi.yml`. |
| `injector_placements: ipv4 can only be set on an entry with count = 1.` | `ipv4` imposée sur une entrée répétée. | Retirer `ipv4` (bloc d'adresses) ou passer `count` à 1. |
| `unable to create VM <VMID>: config file already exists` (clone Proxmox, `vm_id_range` renseigné) | Le VMID tiré par tofu est déjà pris par une autre VM du cluster (autre campagne ou VM hors injecteurs). | Garder une plage large réservée aux injecteurs. Vérifier qui occupe ce VMID, puis relancer le cycle. |
| `cfs-lock 'storage-…' error: got lock request timeout` (clonage ou destruction Proxmox) | Parallélisme OpenTofu par défaut (`10`) trop élevé sur un stockage partagé (ex. Ceph) : la file d'attente devant le verrou cluster dépasse 60 s. | Ajouter `TF_CLI_ARGS_apply="-parallelism=3"` et `TF_CLI_ARGS_destroy="-parallelism=3"` dans `local/env-proxmox` (voir `examples/env-proxmox.example`). En nettoyage manuel : `tofu destroy -parallelism=2`. |
| `préparation trop longue : START_AT trop proche` (`conductor.sh`) | La création des comptes et documents dépasse `conductor_delay` (défaut `180` s). | Augmenter `conductor_delay` dans `extra_cycle_vars` ou `-e conductor_delay=420`. |

## Codes de sortie de `conductor.sh`

| Code | Signification |
|---|---|
| 0 | Campagne complète. |
| 1 | Erreur. |
| 2 | Campagne incomplète (acceptée si `accept_incomplete=true`). |
| 124 | `max_duration` dépassée, arrêt propre. |
| 130 | Campagne interrompue. |

## SSH

| Symptôme | Cause | Solution |
|---|---|---|
| Code 255 entre leader et follower | Clé d'hôte inconnue (`BatchMode`) ou clé du leader non autorisée. | Relancer `run-test.yml`, qui repose les clés et `known_hosts`. |
| Alerte de changement de clé d'hôte | VM recréée avec la même IP. | Géré par `run-test.yml`. À la main : `ssh-keygen -R <ip>`. |
| Avertissement d'écart d'horloge > 2 s | Horloges des injecteurs non synchronisées. | Non bloquant. Vérifier `systemd-timesyncd` sur les injecteurs. |

## Image

| Symptôme | Cause | Solution |
|---|---|---|
| `/dev/kvm` absent ou inaccessible | Compte hors du groupe `kvm`, ou virtualisation non disponible. | Ajouter le compte au groupe `kvm` et se reconnecter, sinon `--tcg` (très lent). Sur une VM : virtualisation imbriquée (CPU `host`). |
| `xorriso, mkisofs or genisoimage is required` | Outil de création d'ISO cloud-init absent. | Installer `xorriso`. |
| `storage does not have the import content type` | Stockage Proxmox sans le type de contenu `import`. | `pvesm set <stockage> --content <contenu actuel>,import` (Proxmox 8.4+). |
| `VMID ... already exists` ou `image ... already exists` | Modèle ou image du même VMID ou du même nom déjà présent. | Autre `--vmid` ou `--name`, ou `--replace-previous` (modèle `injecteur-image` seulement). |
| `Le modèle <VMID> existe déjà` (build-image Proxmox) | `image_vm_id` (défaut 9100) est déjà pris par une VM qui n'est pas le modèle étiqueté `injecteur-image`. | Choisir un autre VMID dans `image_vm_id` et `template_vm_id` ([INSTALL.md](INSTALL.md), section 5.5). Le playbook ne supprime jamais une autre VM. |
| `SSH host is node X, but PVE_NODE is Y` | `PVE_SSH_HOST` pointe vers un autre nœud. | Mettre dans `PVE_SSH_HOST` le nœud qui hébergera le modèle. |
| Repli `packer/proxmox/` : droits refusés sur `download-url` | Rôles Proxmox incomplets. | Rôles `InfrajectorImage` et `InfrajectorNetwork` ([INSTALL.md](INSTALL.md), section 4). |
| Repli `packer/proxmox/` : Packer n'arrive pas en SSH | L'image Debian n'a pas d'agent : Packer ne trouve pas l'IP seul. | `build_ipv4` fixe, joignable, hors des IP des injecteurs. |
| Repli `packer/ovh/` : erreur 409 « Multiple possible networks found » | Projet OVH à plusieurs réseaux. | Renseigner `network_id` avec l'UUID d'`Ext-Net` (`openstack network list`). |
| Build OVH : image already exists and is not a private image tagged injecteur-image | Une image du même nom existe déjà, publique ou sans l'étiquette `injecteur-image`. | La laisser ou la supprimer à la main, ou choisir un autre `image_name`. L'image modèle d'injecteur n'est pas touchée. |
| Build : `Could not get lock /var/lib/dpkg/lock-frontend` | `unattended-upgrades` tourne au premier démarrage de la VM de construction et tient le verrou apt. | `packer/scripts/provision.sh` attend jusqu'à 10 min (`DPkg::Lock::Timeout=600`) : mettre le dépôt à jour, puis relancer le build. |

## OVH

| Symptôme | Cause | Solution |
|---|---|---|
| Les injecteurs ne joignent pas les cibles | Un `proxmox-vars.yml` passé par erreur : IP privées dans `/etc/hosts`. | Ne pas passer de `proxmox-vars.yml` sur une campagne OVH. |
| Tags refusés par l'API | L'API OpenStack du projet refuse les tags. | `openstack_tags = false` dans `ovh.tfvars`. |
| `Your query returned no results` sur `data.openstack_images_image_v2` | Image OVH absente, `image_name` différent, ou image dans une autre région. | Vérifier `image_name` dans `local/ovh.tfvars` et `openstack image list --private` ; reconstruire l'image (`build-image-ovh`). |

## NetBird

| Symptôme | Cause | Solution |
|---|---|---|
| `netbird_enabled=true: set netbird_management_url` | URL vide ou `local/netbird-setup-key` absent. | Renseigner `netbird_management_url` ; créer le fichier (mode 600), setup key seule. |
| `netbird not found` | Image modèle d'injecteur sans agent. | Reconstruire l'image avec `install_netbird = true`, puis mettre à jour `template_vm_id` ou `image_name`. |
| `netbird up failed` | Setup key expirée, révoquée ou fausse, ou management injoignable (HTTPS sortant). | Vérifier la setup key avec l'administrateur NetBird ; tester l'URL depuis l'injecteur (`curl -I <URL>`). |
| Attente de l'IP NetBird ou du SSH dépassée | Pair non connecté, ou règle NetBird sans SSH (22) depuis la machine de pilotage. | `sudo netbird status -d` sur l'injecteur (par l'IP locale) ; vérifier groupe et règles avec l'administrateur. Augmenter `netbird_timeout` si lent. |
| Code 255 entre leader et follower avec NetBird | Règle NetBird sans SSH entre injecteurs. | Faire ajouter la règle SSH (22) entre injecteurs du groupe. |
| Ping vers une IP NetBird sans réponse | Normal : seul SSH passe. | Tester par SSH. |

## Multi-fournisseur

| Symptôme | Cause | Solution |
|---|---|---|
| `providers: each entry needs a name` | Fournisseur inconnu ou en double, `count` absent, `var_files` pas en liste, ou total hors de 2 à `max_injectors`. | Corriger `local/multi.yml` ; relever `max_injectors` si besoin (`ansible/group_vars/all.yml`). |
| `Several providers: add -e netbird_enabled=true` | Plusieurs fournisseurs sans NetBird. | Ajouter `-e netbird_enabled=true -e netbird_management_url=<URL>`. |
| `missing environment variables` pour un des fournisseurs | Un seul fichier d'identifiants sourcé. | Sourcer `local/env-proxmox` et `local/env-ovh` dans le même terminal. |
| `Merged inventory: exactly one leader` | Inventaire d'un ancien cycle, ou `.tfvars` qui imposent des noms ou IP identiques. | Vérifier `inventory-*.json` dans `<results_dir>/<campaign>/` et les `.tfvars`. |
| `tofu destroy failed for <fournisseur>` | Destroy en échec chez ce fournisseur (les autres ont été détruits). | Lancer la commande affichée pour ce fournisseur, puis vérifier (`tofu state list` vide). |

## Semaphore

| Symptôme | Cause | Solution |
|---|---|---|
| La tâche tourne sur le serveur Semaphore au lieu de la VM | Inventaire en `localhost` ou `ansible_connection=local`. | Inventaire d'après `examples/semaphore-inventory.ini.example` : un seul hôte, groupe `infrajector`. |
| `UNREACHABLE` ou échec SSH vers la VM | Alias, compte ou `-F` incorrect, ou session Teleport coupée. | Vérifier l'inventaire Semaphore (alias, compte, `-F /opt/machine-id/ssh_config`). Tester `ssh -F /opt/machine-id/ssh_config <alias>` depuis le serveur Semaphore. |
| `campaign is missing or invalid` | Extra vars sans `campaign`, ou format invalide. | Minuscules, chiffres et tirets, 2 à 21 caractères. |
| Le `source` d'un `env-*` échoue ou la tâche reste bloquée | `OS_PASSWORD` absent de `local/env-ovh` (prompt au `source`). | L'écrire dans le fichier sur la VM (mode 600), aucun prompt. |
| Timeout de la tâche Semaphore | Cycle plus long que `cycle_timeout`, ou session SSH interrompue. | Augmenter `cycle_timeout` (secondes). Contrôler sur la VM si le cycle continue (`local/results/<campaign>/`). |
| `git pull --ff-only` refusé | Dépôt de la VM divergé ou modifications locales. | Laisser `git_pull=false` et régler le dépôt sur la VM à la main. |
| `full-cycle.yml not found` | Mauvais `repo_dir`, ou dépôt absent sur la VM. | Vérifier `repo_dir` (défaut `/srv/data/infrajector`). |

Problème non listé ? Merci d'ouvrir un [ticket](https://github.com/aukfood/infrajector/issues).
