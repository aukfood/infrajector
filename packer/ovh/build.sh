#!/usr/bin/env bash
# Construit l'image modèle d'injecteur directement sur OVH (API OpenStack).
# Nom publié fixe (image_name, défaut injector-debian13). Packer construit sous
# un nom temporaire ; après un build réussi, les anciennes images privées de ce
# nom, étiquetées injecteur-image, sont supprimées, puis la nouvelle est
# renommée. Une image publique, ou privée sans cette étiquette, n'est jamais
# touchée : le script s'arrête (avant le build s'il le peut, sinon l'image
# temporaire est laissée en place). En cas d'échec du build, l'ancienne image
# reste intacte.
#
# Usage (après « source local/env-ovh » et « packer init . » dans packer/ovh/) :
#   ./build.sh ~/infrajector/local/ovh.pkrvars.hcl
#   ./build.sh --validate ~/infrajector/local/ovh.pkrvars.hcl
set -euo pipefail
set +o xtrace

validate=false
if [ "${1:-}" = "--validate" ]; then validate=true; shift; fi
var_file="${1:?usage: $0 [--validate] FILE.pkrvars.hcl [packer options]}"
shift
[ -f "${var_file}" ] || { echo "ERROR: ${var_file} not found" >&2; exit 1; }
var_file="$(realpath "${var_file}")"
cd "$(dirname "$0")"

hcl_string() {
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

image_name="$(hcl_string image_name injector-debian13)"
case "${image_name}" in
  ''|*[!A-Za-z0-9._-]*)
    echo "ERROR: invalid image_name ${image_name}" >&2
    exit 1
    ;;
esac

if ${validate}; then
  exec packer validate -var-file="${var_file}" "$@" .
fi

command -v packer >/dev/null || { echo "ERROR: packer not found in PATH" >&2; exit 1; }
command -v openstack >/dev/null || { echo "ERROR: openstack is required (python-openstackclient)" >&2; exit 1; }
command -v jq >/dev/null || { echo "ERROR: jq is required" >&2; exit 1; }

# Identifiants déjà chargés (openrc / env-ovh). Aucun secret n'est affiché.
: "${OS_AUTH_URL:?ERROR: OS_AUTH_URL is empty; source your OpenStack RC or local/env-ovh}"
if [ -z "${OS_USERNAME:-}" ] && [ -z "${OS_TOKEN:-}" ] && [ -z "${OS_APPLICATION_CREDENTIAL_ID:-}" ]; then
  echo "ERROR: set OS_USERNAME, OS_TOKEN or OS_APPLICATION_CREDENTIAL_ID (source your OpenStack RC)" >&2
  exit 1
fi

# Pour chaque ID : "id|visibility|tagged" (tagged = 1 si étiquette injecteur-image).
image_records() {
  local id vis tags tagged
  while read -r id; do
    [ -n "${id}" ] || continue
    vis="$(openstack image show "${id}" -f value -c visibility)"
    tags="$(openstack image show "${id}" -f json -c tags)"
    tagged=0
    if jq -e '.tags | index("injecteur-image") != null' <<<"${tags}" >/dev/null; then
      tagged=1
    fi
    printf '%s|%s|%s\n' "${id}" "${vis}" "${tagged}"
  done < <(openstack image list --name "${image_name}" -f value -c ID)
}

conflict_or_old() {
  # Sortie : CONFLICT lines on stderr + exit 2, or OLD ids on stdout.
  local rec id vis tagged
  conflict=false
  old_ids=()
  while IFS='|' read -r id vis tagged; do
    [ -n "${id}" ] || continue
    if [ "${vis}" = "private" ] && [ "${tagged}" = "1" ]; then
      old_ids+=("${id}")
    else
      echo "ERROR: image ${image_name} already exists (id ${id}, visibility ${vis}) and is not a private image tagged injecteur-image; nothing was changed." >&2
      conflict=true
    fi
  done < <(image_records)
  if ${conflict}; then
    return 2
  fi
  printf '%s\n' "${old_ids[@]+"${old_ids[@]}"}"
}

if ! old_before="$(conflict_or_old)"; then
  exit 2
fi

temp_name="${image_name}-building-$(date +%Y%m%d%H%M%S)"
echo "Building temporary image ${temp_name} (published name ${image_name})"
packer build -var-file="${var_file}" -var "image_name=${temp_name}" "$@" .

if ! old_after="$(conflict_or_old)"; then
  echo "ERROR: temporary image ${temp_name} was kept; the existing ${image_name} was not modified." >&2
  exit 2
fi

for id in ${old_after}; do
  echo "Deleting previous image ${id} (${image_name}, tagged injecteur-image)"
  openstack image delete "${id}"
done

new_id="$(openstack image show "${temp_name}" -f value -c id)"
[ -n "${new_id}" ] || { echo "ERROR: temporary image ${temp_name} not found after the build" >&2; exit 1; }
echo "Publishing image ${new_id} as ${image_name}"
openstack image set --name "${image_name}" "${new_id}"
echo "Image published: ${image_name} (id ${new_id})"
