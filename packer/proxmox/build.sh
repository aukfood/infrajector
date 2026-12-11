#!/usr/bin/env bash
# Construit le modèle des injecteurs depuis l'image cloud officielle Debian.
# API Proxmox seule, aucun SSH sur le nœud. Autre chemin, avec SSH root sur le nœud :
# ../build-qemu.sh puis ../import-proxmox.sh.
# Lance dans l'ordre les trois builds de injector.pkr.hcl :
#   base (VM de base temporaire) -> injector (modèle image_vm_id) -> cleanup (base supprimée).
# Le build « cleanup » est lancé même si le build « injector » échoue.
#
# Usage (après « source local/env-proxmox » et « packer init . » dans packer/proxmox/) :
#   ./build.sh ~/infrajector/local/proxmox.pkrvars.hcl [options packer, ex. -var debian_release=AAAAMMJJ-N]
#   ./build.sh --validate ~/infrajector/local/proxmox.pkrvars.hcl   # packer validate seulement
#   ./build.sh --replace-previous ~/infrajector/local/proxmox.pkrvars.hcl
#     --replace-previous ne supprime que le VMID cible s'il s'agit d'un modèle
#     étiqueté injecteur-image. Toute autre VM est laissée intacte, et le script
#     s'arrête.
set -euo pipefail
set +o xtrace

validate=false
replace_previous=false
while [ $# -gt 0 ]; do
  case "$1" in
    --validate) validate=true; shift ;;
    --replace-previous) replace_previous=true; shift ;;
    -h|--help)
      echo "usage: $0 [--validate] [--replace-previous] FILE.pkrvars.hcl [packer options]" >&2
      exit 0
      ;;
    -*)
      # Les options Packer commencent après le fichier de variables.
      break
      ;;
    *)
      break
      ;;
  esac
done

var_file="${1:?usage: $0 [--validate] [--replace-previous] FILE.pkrvars.hcl [packer options]}"
shift
[ -f "${var_file}" ] || { echo "ERROR: ${var_file} not found" >&2; exit 1; }
# Chemin absolu avant tout cd : un fichier relatif est résolu depuis le répertoire d'appel.
var_file="$(realpath "${var_file}")"
cd "$(dirname "$0")"
command -v jq >/dev/null || { echo "ERROR: jq is required" >&2; exit 1; }

if ${validate}; then
  exec packer validate -var-file="${var_file}" "$@" .
fi

hcl_value() {
  awk -v key="$1" -v def="$2" '
    $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
      sub(/#.*/, "")
      sub(/^[^=]*=/, "")
      gsub(/^[[:space:]]+|[[:space:]]+$/, "")
      gsub(/^["'\'']|["'\'']$/, "")
      print
      found = 1
      exit
    }
    END { if (!found) print def }
  ' "${var_file}"
}

# Avant Packer : si le VMID du modèle existe déjà, le remplacer seulement
# (--replace-previous) lorsqu'il s'agit d'un modèle étiqueté injecteur-image.
replace_existing_template() {
  local vmid node_default insecure API
  # auth_header_file : pas local, le trap EXIT s'y réfère après le retour.
  local CURL rep vm node name tags template typ has_tag cfg cfg_tpl t
  vmid="$(hcl_value image_vm_id 9100)"
  node_default="$(hcl_value proxmox_node pve1)"
  insecure="$(hcl_value proxmox_insecure false)"
  case "${vmid}" in
    ''|*[!0-9]*) echo "ERROR: invalid image_vm_id ${vmid}" >&2; exit 1 ;;
  esac

  : "${PROXMOX_VE_ENDPOINT:?PROXMOX_VE_ENDPOINT missing (source local/env-proxmox)}"
  : "${PROXMOX_VE_API_TOKEN:?PROXMOX_VE_API_TOKEN missing (source local/env-proxmox)}"
  command -v curl >/dev/null || { echo "ERROR: curl is required" >&2; exit 1; }

  API="${PROXMOX_VE_ENDPOINT%/}/api2/json"
  auth_header_file="$(umask 077 && mktemp "${TMPDIR:-/tmp}/infrajector-pve-auth.XXXXXX")"
  trap 'rm -f -- "${auth_header_file}"' EXIT
  printf 'Authorization: PVEAPIToken=%s\n' "${PROXMOX_VE_API_TOKEN}" >"${auth_header_file}"
  CURL=(curl -sS --fail-with-body --connect-timeout 15 -H "@${auth_header_file}")
  if [ "${insecure}" = "true" ] || [ "${PROXMOX_INSECURE:-false}" = "true" ]; then
    CURL+=(-k)
  fi

  rep="$("${CURL[@]}" -G -X GET "${API}/cluster/resources" --data-urlencode "type=vm")" || {
    echo "ERROR: Proxmox API request failed" >&2
    exit 1
  }
  vm="$(jq -c --argjson id "${vmid}" '.data[]? | select(.vmid == $id)' <<<"${rep}")"
  if [ -z "${vm}" ] || [ "${vm}" = "null" ]; then
    return 0
  fi

  node="$(jq -r '.node // empty' <<<"${vm}")"
  name="$(jq -r '.name // empty' <<<"${vm}")"
  tags="$(jq -r '.tags // empty' <<<"${vm}")"
  template="$(jq -r '.template // 0' <<<"${vm}")"
  typ="$(jq -r '.type // empty' <<<"${vm}")"
  [ -n "${node}" ] || node="${node_default}"

  if [ -n "${node}" ] && { [ -z "${tags}" ] || [ "${template}" != "1" ]; }; then
    if cfg="$("${CURL[@]}" -G -X GET "${API}/nodes/${node}/qemu/${vmid}/config")"; then
      [ -z "${tags}" ] && tags="$(jq -r '.data.tags // empty' <<<"${cfg}")"
      cfg_tpl="$(jq -r '.data.template // 0' <<<"${cfg}")"
      [ "${cfg_tpl}" = "1" ] && template=1
      [ -z "${name}" ] && name="$(jq -r '.data.name // empty' <<<"${cfg}")"
    fi
  fi

  case "${name}" in
    aukfood-*)
      echo "ERROR: VMID ${vmid} is named ${name}: aukfood-* names are never touched" >&2
      exit 1
      ;;
  esac

  has_tag=false
  IFS=';' read -r -a tag_arr <<< "${tags}"
  for t in "${tag_arr[@]}"; do
    t="${t#"${t%%[![:space:]]*}"}"
    t="${t%"${t##*[![:space:]]}"}"
    if [ "${t}" = "injecteur-image" ]; then
      has_tag=true
    fi
  done

  if [ "${typ}" = "lxc" ] || ! { [ "${template}" = "1" ] || [ "${template}" = "true" ]; } || ! ${has_tag}; then
    echo "ERROR: VMID ${vmid} exists (name ${name:-unknown}, tags ${tags:-none}) but is not a template tagged injecteur-image; nothing deleted." >&2
    exit 1
  fi

  if ! ${replace_previous}; then
    echo "ERROR: VMID ${vmid} already exists (name ${name}); this script will not overwrite it. Rerun with --replace-previous only if it is a template tagged injecteur-image." >&2
    exit 1
  fi

  echo "Deleting previous template ${vmid} (${name}, --replace-previous)"
  "${CURL[@]}" -G -X DELETE "${API}/nodes/${node}/qemu/${vmid}" \
    --data-urlencode "purge=1" \
    --data-urlencode "destroy-unreferenced-disks=1" >/dev/null
}

replace_existing_template

packer build -var-file="${var_file}" "$@" -only='base.null.base' .
status=0
packer build -var-file="${var_file}" "$@" -only='injector.proxmox-clone.injector' . || status=$?
packer build -var-file="${var_file}" "$@" -only='cleanup.null.base' . || true
exit "${status}"
