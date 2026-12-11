#!/usr/bin/env bash
# Importe un qcow2 d'injecteur dans un projet OpenStack (OVH Public Cloud, IONOS, …).
# N'efface rien par défaut. --replace-previous remplace l'image privée déjà
# présente du même nom, uniquement si elle porte l'étiquette injecteur-image,
# et peut aussi supprimer d'anciennes images datées du même préfixe
# (injector-debian13-AAAAMMJJ) portant cette étiquette. Une image publique, ou
# privée sans cette étiquette, n'est jamais touchée.
# Scaleway (import via S3) n'est pas implémenté.
#
# Usage (après « source local/env-ovh » ou l'équivalent OpenStack) :
#   ./import-openstack.sh /chemin/injector-debian13.qcow2
#   ./import-openstack.sh --name injector-debian13 FILE.qcow2
#   ./import-openstack.sh --replace-previous FILE.qcow2
set -euo pipefail

replace_previous=false
image_name=""
while [ $# -gt 0 ]; do
  case "$1" in
    --replace-previous) replace_previous=true; shift ;;
    --name)
      image_name="${2:?--name needs a value}"
      shift 2
      ;;
    -h|--help)
      echo "usage: $0 [--replace-previous] [--name NAME] FILE.qcow2" >&2
      exit 0
      ;;
    --) shift; break ;;
    -*) echo "ERROR: unknown option $1" >&2; exit 1; ;;
    *) break ;;
  esac
done

file="${1:?usage: $0 [--replace-previous] [--name NAME] FILE.qcow2}"
[ -f "${file}" ] || { echo "ERROR: ${file} not found" >&2; exit 1; }
case "${file}" in
  *.qcow2) ;;
  *)
    echo "ERROR: ${file} must be a .qcow2 image" >&2
    exit 1
    ;;
esac

command -v openstack >/dev/null || { echo "ERROR: openstack is required (python-openstackclient)" >&2; exit 1; }

# Identifiants déjà chargés (openrc / env-ovh). Aucun secret n'est affiché.
: "${OS_AUTH_URL:?ERROR: OS_AUTH_URL is empty; source your OpenStack RC or local/env-ovh}"
if [ -z "${OS_USERNAME:-}" ] && [ -z "${OS_TOKEN:-}" ] && [ -z "${OS_APPLICATION_CREDENTIAL_ID:-}" ]; then
  echo "ERROR: set OS_USERNAME, OS_TOKEN or OS_APPLICATION_CREDENTIAL_ID (source your OpenStack RC)" >&2
  exit 1
fi
if [ -z "${OS_PROJECT_ID:-}" ] && [ -z "${OS_TENANT_ID:-}" ] && [ -z "${OS_PROJECT_NAME:-}" ] && [ -z "${OS_TENANT_NAME:-}" ]; then
  echo "ERROR: set OS_PROJECT_ID (or OS_PROJECT_NAME / OS_TENANT_*)" >&2
  exit 1
fi

base="$(basename "${file}")"
base="${base%.qcow2}"
if [ -z "${image_name}" ]; then
  image_name="${base}"
fi
# Préfixe sans une éventuelle date AAAAMMJJ finale (injector-debian13-AAAAMMJJ -> injector-debian13).
prefix="${image_name}"
if [[ "${prefix}" =~ ^(.+)-[0-9]{8}$ ]]; then
  prefix="${BASH_REMATCH[1]}"
fi

[ -f "${file}.sha256" ] || { echo "ERROR: ${file}.sha256 not found" >&2; exit 1; }
echo "Checking ${file}.sha256"
(cd "$(dirname "${file}")" && sha256sum -c "$(basename "${file}").sha256")

# Nom déjà pris : sans --replace-previous, refus. Avec, uniquement une image privée
# étiquetée injecteur-image (même logique que packer/ovh/build.sh).
if openstack image show "${image_name}" >/dev/null 2>&1; then
  mapfile -t existing < <(openstack image list --private --tag injecteur-image --name "${image_name}" -f value -c ID)
  if [ "${#existing[@]}" -eq 0 ] || [ -z "${existing[0]:-}" ]; then
    echo "ERROR: image ${image_name} already exists and is not a private image tagged injecteur-image; nothing was changed." >&2
    exit 1
  fi
  if ! ${replace_previous}; then
    echo "ERROR: image ${image_name} already exists; rerun with --replace-previous to replace this private injecteur-image." >&2
    exit 1
  fi
  for id in "${existing[@]}"; do
    [ -n "${id}" ] || continue
    echo "Deleting previous image ${id} (${image_name}, --replace-previous)"
    openstack image delete "${id}"
  done
fi

echo "Creating private image ${image_name} (tags injecteur-image, packer)"
openstack image create \
  --disk-format qcow2 \
  --container-format bare \
  --private \
  --file "${file}" \
  --tag injecteur-image \
  --tag packer \
  "${image_name}"

echo "Imported ${image_name}."

if ! ${replace_previous}; then
  echo "Previous images were kept (default). To replace ${image_name} or delete older ${prefix}-AAAAMMJJ images tagged injecteur-image, rerun with --replace-previous."
  exit 0
fi

# Anciennes images datées du même préfixe, étiquette injecteur-image, autre nom que celui qu'on vient de créer.
mapfile -t previous < <(openstack image list --private --tag injecteur-image -f value -c Name | \
  awk -v pfx="${prefix}" -v keep="${image_name}" '
    $0 != keep && $0 ~ "^" pfx "-[0-9]{8}$" { print }
  ')
if [ "${#previous[@]}" -eq 0 ]; then
  echo "No previous ${prefix}-AAAAMMJJ image to delete."
  exit 0
fi
for old in "${previous[@]}"; do
  echo "Deleting previous image ${old} (--replace-previous)"
  openstack image delete "${old}"
done
