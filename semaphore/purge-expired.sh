#!/usr/bin/env bash
# Brouillon. Purge des campagnes expirées (filet de sécurité).
# Lit la date d'expiration des VM dans l'état de chaque workspace OpenTofu :
#   Proxmox : étiquette expire-AAAAMMJJ ; OVH (OpenStack) : métadonnée expire.
# Par défaut : affiche seulement. Avec --apply : tofu destroy des workspaces expirés.
# À lancer depuis le dossier du fournisseur, déjà initialisé avec son dossier d'état :
#   tofu/proxmox (PROXMOX_VE_* dans l'environnement) ou tofu/ovh (OS_*, testé).
set -euo pipefail
APPLY=0; [[ "${1:-}" == "--apply" ]] && APPLY=1
today="$(date +%Y%m%d)"
unset TF_WORKSPACE
for ws in $(tofu workspace list | tr -d ' *'); do
  [[ "$ws" == default || -z "$ws" ]] && continue
  exp="$(TF_WORKSPACE="$ws" tofu state pull | jq -r '
    ([.resources[]? | select(.type == "proxmox_virtual_environment_vm")
      | .instances[].attributes.tags[]? | select(startswith("expire-")) | ltrimstr("expire-")]
     + [.resources[]? | select(.type == "openstack_compute_instance_v2")
      | .instances[].attributes.metadata.expire? // empty])[0] // empty')"
  if [[ -z "$exp" ]]; then echo "$ws: no VM in state (nothing to do)"; continue; fi
  if [[ "$exp" < "$today" ]]; then
    echo "$ws: expired on $exp"
    if (( APPLY )); then
      TF_WORKSPACE="$ws" tofu destroy -auto-approve -input=false \
        -var "campaign=$ws" -var "expiration=$exp" -var "ssh_public_key=purge"
    fi
  else
    echo "$ws: expires on $exp (kept)"
  fi
done
(( APPLY )) || echo "Nothing was destroyed (rerun with --apply)."
