# Semaphore : modèles, questionnaire et secrets (brouillon)

Le lancement opérationnel depuis Semaphore se fait par `launch-full-cycle.yml`
(cycle exécuté sur la VM de pilotage, via un bot Teleport). Inventaire
d'exemple : `examples/semaphore-inventory.ini.example`. Installation :
[INSTALL.md](../INSTALL.md), section 8. L'image modèle d'injecteur se construit par
`build-image.yml` (même connexion, section 8.5). Les notes ci-dessous décrivent aussi
des modèles séparés : brouillon, non utilisé tel quel.

Accès aux injecteurs : SSH direct par clé. Option NetBird (`netbird_enabled=true`) : la VM
de pilotage est pair NetBird, et l'agent NetBird de l'image modèle d'injecteur est inscrit
par Ansible sur chaque VM temporaire (pair ephemeral, supprimé après la destruction).

Lancement : pas de runner Semaphore. Semaphore se connecte à la machine de pilotage par
Teleport (bot Teleport côté Semaphore, nœud étiqueté `semaphore=managed`), en `sysadmin`, et
y lance `full-cycle` : dépôt, `local/` et clé SSH de campagne sont ceux de ce compte.

Rien n'est créé dans Semaphore : ce sont des notes de configuration à valider.
Les noms de fonctions (OpenTofu, workspaces, questionnaire) sont à vérifier sur la
version de Semaphore installée.

## Dépôt
- Un dépôt « infra » (nom à confirmer) avec `tofu/proxmox/`, `tofu/ovh/` et `ansible/`.
  Modèles OpenTofu 1 et 3 : sous-dossier `tofu/<provider>`.
- Le projet de test (nextcloud-user-simulator) n'est PAS dans ce dépôt : Ansible le
  clone sur les VM à la version `project_version`.

## Modèles (templates)
| # | Nom | Type | Rôle |
|---|-----|------|------|
| 1 | `injectors-create` | OpenTofu, `apply` | Crée les VM de la campagne, écrit `inventory.json` |
| 2 | `run-test` | Ansible, `ansible/run-test.yml` | Prérequis, conductor.conf, conductor.sh, rapatriement, statut |
| 3 | `injectors-destroy` | OpenTofu, `destroy` | Détruit les VM de CETTE campagne (même workspace) |
| 4 | `injectors-purge` | Shell, planifié (quotidien) | `semaphore/purge-expired.sh`, une fois par fournisseur, lancé depuis `tofu/proxmox` puis `tofu/ovh` (affiche seulement ; `--apply` détruit les workspaces dont l'étiquette `expire-` ou la métadonnée `expire` est passée) |
| 5 | `full-cycle` | Ansible, `ansible/full-cycle.yml` | 1 + 2 + 3 en une seule tâche (recommandé), `keep_on_failure` |

Avec les modèles séparés 1-2-3, Semaphore n'enchaîne pas sur échec : lancer 3 même si 2 échoue
(les journaux sont rapatriés avant, dans le bloc `always`). La purge (4) est le
filet de sécurité.

### Modèle 5 `full-cycle` (création + campagne + destruction)
- Un seul play localhost : `tofu init` + `apply` (workspace = `campaign`), `run-test.yml`
  lancé en ansible-playbook enfant (journal `full-cycle-<timestamp>.log` à côté des
  résultats), puis `tofu destroy` du workspace. Le destroy a lieu même si la campagne
  échoue, sauf `keep_on_failure=true` (VM gardées, commandes de reprise affichées).
- Variables en plus du questionnaire des modèles 1 et 2 :
  `tofu_var_files` (liste de `.tfvars` sur la machine Semaphore),
  `tofu_vars` (dict, ex. `{"expiration": "AAAAMMJJ", "injector_count": 2}`),
  `provider` (`proxmox` par défaut, ou `ovh` : dossier `tofu/ovh`, testé),
  `tofu_state_root` (défaut `local/tofu-state` du dépôt ; l'état va dans
  `<tofu_state_root>-<provider>`, ex. `…/tofu-state-proxmox` et `…/tofu-state-ovh`),
  `keep_on_failure` (défaut `false`), `tofu_delete_workspace` (défaut `false`).
- Environnement : `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_API_TOKEN` (Key Store) pour Proxmox ;
  `OS_AUTH_URL`, `OS_USERNAME`, `OS_PASSWORD`, `OS_PROJECT_ID`, `OS_REGION_NAME`,
  `OS_USER_DOMAIN_NAME`, `OS_PROJECT_DOMAIN_NAME` (fichier openrc d'OVH) pour OVH ;
  `ANSIBLE_CONFIG=ansible/ansible.cfg` ; **ne pas** définir `TF_WORKSPACE` (ou alors égal à
  la campagne). `tofu` doit être dans le PATH de `sysadmin` sur la machine de pilotage. Optionnel :
  `TF_PLUGIN_CACHE_DIR` pour ne pas retélécharger le provider à chaque tâche.
- Collections : `ansible/requirements.yml` (`community.general`). Selon la version de
  Semaphore, l'installation automatique cherche `collections/requirements.yml` : à vérifier,
  sinon `ansible-galaxy collection install -r ansible/requirements.yml` sur la machine de pilotage.
- Limite : la sortie du cycle n'apparaît dans Semaphore qu'à la fin (80 dernières
  lignes) ; suivi en direct par `tail -f` du journal complet `cycle-*.log`.

Workspace OpenTofu = identifiant de campagne (`TF_WORKSPACE=<campaign>` dans
l'environnement de la tâche). État : `local/tofu-state-proxmox/` (Proxmox) et
`local/tofu-state-ovh/` (OVH) du dépôt, soit `<tofu_state_root>-<provider>`, backend local.
Un destroy ne voit donc que les ressources de cette campagne.

Si Semaphore clone le dépôt dans un dossier temporaire, `local/` serait perdu : passer alors
un dossier fixe hors du clone, par exemple `/srv/infrajector` (`data_root=/srv/infrajector`
pour `control-node.yml` ; `tofu_state_root=/srv/infrajector/tofu-state`,
`results_dir`, `scenarios_dir`, `media_source_dir` sous `/srv/infrajector/` pour les cycles).

## Questionnaire (survey)
| Variable | Modèles | Exemple | Remarque |
|----------|---------|---------|----------|
| `campaign` | 1, 2, 3 | `c20261120a` | minuscules, chiffres, tirets |
| `vcpu` | 1 | `4` | vCPU par injecteur Proxmox (défaut 4) |
| `ram_mb` | 1 | `8192` | RAM en Mio, Proxmox (défaut 8192, soit 8 Go) |
| `disk_gb` | 1 | `30` | disque en Go, Proxmox (défaut 30) |
| `flavor` | 1 | `d2-8` | gabarit OVH (défaut d2-8 : 4 vCPU / 8 Go) |
| `max_browsers_per_vm` | 2 | `2` | navigateurs par VM (défaut 2 ; adapter à la taille) |
| `injector_count` | 1 | `2` | nombre de VM (défaut 2) |
| `expiration` | 1 | `AAAAMMJJ` | format AAAAMMJJ |
| `access_mode` | 1, 2 | `ssh_direct` | facultatif : seule valeur possible (SSH direct par clé) |
| `scenario` | 2 | `talk-30.json` | fichier dans `scenarios_dir` (`local/scenarios/` par défaut) |
| `project_version` | 2 | `3952ca6` | commit ou étiquette |
| `conductor_delay` | 2 | `180` | `--delay`, minimum 90 |
| `start_at` | 2 | vide | `--start-at`, fuseau obligatoire |
| `max_duration` | 2 | `3600` | arrêt propre au-delà |
| `accept_incomplete` | 2 | `false` | code 2 = réussite avec avertissement |
| `cleanup` | 2 | `true` | `false` = `--no-cleanup` |
| `run_campaign` | 2 | `true` | `false` = tout préparer (dont `--dry-run`) sans lancer conductor.sh |

Les URL des cibles (`nextcloud_target_url`, `hpb_target_url`) et les drapeaux
`check_targets` / `validate_target_certificates` viennent typiquement du fichier
de variables du labo (pas du questionnaire) : le leader les interroge juste
avant le vrai lancement. Une URL vide ignore cette cible. La liste
`extra_hosts` (`name`, `ip`) est écrite dans `/etc/hosts` de tous
les injecteurs dès les prérequis (y compris si `run_campaign=false`).

## Configuration Ansible
Semaphore lance `ansible-playbook` depuis la racine du dépôt : `ansible/ansible.cfg` n'est
alors pas lu (Ansible ne lit que le dossier courant). Mettre `ANSIBLE_CONFIG=ansible/ansible.cfg`
dans l'environnement du modèle 2 (sinon les clés d'hôte des VM neuves bloquent la connexion).
Inventaire Semaphore du modèle 2 : statique, une ligne `localhost ansible_connection=local`,
avec la clé SSH de campagne comme identifiant utilisateur.

## Key Store / environnement (aucune valeur dans Git)
- `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_API_TOKEN` : jeton `tofu@pve!infrajector`.
  Sur le labo : `privsep 0`, le jeton hérite des droits de
  `tofu@pve`. Rôle de base `InfrajectorTofu` sur `/` (propagate 1) :
  Datastore.AllocateSpace, Datastore.Audit, SDN.Use, Sys.Audit, VM.Allocate,
  VM.Audit, VM.Clone, VM.Config.CDROM, VM.Config.CPU, VM.Config.Cloudinit,
  VM.Config.Disk, VM.Config.HWType, VM.Config.Memory, VM.Config.Network,
  VM.Config.Options, VM.GuestAgent.Audit, VM.PowerMgmt. Rôles supplémentaires
  `InfrajectorImage` et `InfrajectorNetwork` (voir INSTALL.md, section 4). Alternative
  plus stricte : `privsep 1` (mêmes ACL aussi sur le jeton, y compris `InfrajectorTofu`
  sur `/`). Le choix pour le Proxmox Aukfood n'est pas encore tranché. Jamais en clair
  dans le dépôt ni dans les `.tfvars`.
- OVH : utilisateur OpenStack dédié aux tests (rôle « compute operator » si possible),
  variables `OS_*` ci-dessus ; `OS_PASSWORD` seulement dans le Key Store (ou Passbolt).
- Clé SSH de campagne (privée pour Ansible, publique passée à OpenTofu en `ssh_public_key`).
- `env_content` : contenu du `.env` du leader (GRAFANA_URL, GRAFANA_TOKEN, …).
- Setup key NetBird : fichier `local/netbird-setup-key` (600) sur la machine de pilotage,
  pas dans le Key Store ni dans les variables de tâche.
- Accès au dépôt du projet : inutile pour le dépôt public GitHub par défaut ;
  sinon, jeton de déploiement en lecture seule.

## Correspondance des codes
| conductor.sh | Signification | Semaphore status |
|--------------|---------------|------------------|
| 0 | complet | réussi |
| 2 | incomplet | échec (ou réussi + avertissement si `accept_incomplete`) |
| 1 | erreur | échec |
| 124 | `max_duration` dépassée, arrêt propre | échec |
| 130 | interrompu | échec |
