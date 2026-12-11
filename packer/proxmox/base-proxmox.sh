#!/usr/bin/env bash
# Build Proxmox : crée puis supprime la VM de base temporaire (image cloud Debian).
# Lancé sur le PC par packer/proxmox/build.sh, via l'API Proxmox seulement (curl + jq),
# aucun SSH sur le nœud.
# Le plugin Packer Proxmox ne sait pas importer un qcow2 : ce script fait cette étape,
# puis Packer clone la base.
#   create : télécharge l'image (SHA512 vérifié), crée la VM BASE_VMID et en fait un modèle.
#   delete : supprime BASE_VMID seulement si elle porte l'étiquette BASE_TAG.
# POOL renseigné : base créée dans ce pool (jeton limité à un pool).
# IMPORT_STORAGE : stockage fichier (répertoire, NFS, CephFS), pas RBD ni LVM.
# Proxmox 8.4 ou plus ; privilèges : voir INSTALL.md, section 4.
set -euo pipefail

: "${PROXMOX_VE_ENDPOINT:?PROXMOX_VE_ENDPOINT missing (source local/env-proxmox)}"
: "${PROXMOX_VE_API_TOKEN:?PROXMOX_VE_API_TOKEN missing (source local/env-proxmox)}"
: "${NODE:?}" "${BASE_VMID:?}" "${IMAGE_VMID:?}" "${BASE_TAG:=packer-base}" "${POOL:=}"
: "${DISK_STORAGE:?}" "${IMPORT_STORAGE:=local}" "${BRIDGE:?}" "${VLAN:=}"
: "${DEBIAN_URL_BASE:?}" "${DEBIAN_IMAGE:?}" "${TEMPORARY_BASE:=true}"
: "${PROXMOX_INSECURE:=false}"

[ "${BASE_VMID}" != "${IMAGE_VMID}" ] || { echo "ERROR base: base_vm_id and image_vm_id must be different" >&2; exit 1; }

API="${PROXMOX_VE_ENDPOINT%/}/api2/json"
# En-tête d'authentification dans un fichier temporaire en 600 (curl -H @fichier) :
# le jeton n'apparaît pas dans la liste des processus (ps). Fichier supprimé à la sortie.
auth_header_file="$(umask 077 && mktemp "${TMPDIR:-/tmp}/infrajector-pve-auth.XXXXXX")"
trap 'rm -f -- "${auth_header_file}"' EXIT
printf 'Authorization: PVEAPIToken=%s\n' "${PROXMOX_VE_API_TOKEN}" >"${auth_header_file}"
CURL=(curl -sS --fail-with-body --connect-timeout 15 -H "@${auth_header_file}")
[ "${PROXMOX_INSECURE}" = "true" ] && CURL+=(-k)

info() { printf '==> base : %s\n' "$*"; }
error() { printf 'ERROR base: %s\n' "$*" >&2; exit 1; }

# api MÉTHODE CHEMIN [clé=valeur ...] -> .data (JSON)
api() {
  local method="$1" path="$2" rep
  shift 2
  local args=()
  for kv in "$@"; do args+=(--data-urlencode "${kv}"); done
  if [ "${method}" = "GET" ] || [ "${method}" = "DELETE" ]; then
    rep="$("${CURL[@]}" -G -X "${method}" "${API}${path}" "${args[@]}")" || error "${method} ${path}: ${rep:-no response}"
  else
    rep="$("${CURL[@]}" -X "${method}" "${API}${path}" "${args[@]}")" || error "${method} ${path}: ${rep:-no response}"
  fi
  jq -c '.data' <<<"${rep}"
}

# wait_task UPID (chaîne JSON) : attend la fin d'une tâche Proxmox, échoue si pas OK.
wait_task() {
  local upid status
  upid="$(jq -r '.' <<<"$1")"
  case "${upid}" in UPID:*) ;; *) return 0 ;; esac
  while :; do
    status="$(api GET "/nodes/${NODE}/tasks/$(jq -rn --arg u "${upid}" '$u|@uri')/status")"
    if [ "$(jq -r '.status' <<<"${status}")" = "stopped" ]; then
      [ "$(jq -r '.exitstatus' <<<"${status}")" = "OK" ] && return 0
      error "task ${upid}: $(jq -r '.exitstatus' <<<"${status}")"
    fi
    sleep 3
  done
}

# task MÉTHODE CHEMIN [clé=valeur ...] : appel API puis attente de la tâche lancée.
# (Affectation séparée : une erreur d'API arrête le script grâce à set -e.)
task() {
  local upid
  upid="$(api "$@")"
  wait_task "${upid}"
}

# Ligne de la VM BASE_VMID dans /cluster/resources (vide si absente).
vm_base() {
  api GET /cluster/resources type=vm | jq -c --argjson id "${BASE_VMID}" '.[] | select(.vmid == $id)'
}

delete_base() {
  local vm
  vm="$(vm_base)"
  [ -z "${vm}" ] && { info "VM ${BASE_VMID} absent, nothing to delete"; return 0; }
  if ! jq -e --arg t "${BASE_TAG}" --arg n "${NODE}" \
    '.type == "qemu" and .node == $n and ((.tags // "") | split(";") | index($t) != null)' <<<"${vm}" >/dev/null; then
    error "VM ${BASE_VMID} exists but is not a Packer base (tag ${BASE_TAG} on ${NODE}): nothing deleted, pick another base_vm_id"
  fi
  info "deleting old base ${BASE_VMID}"
  task DELETE "/nodes/${NODE}/qemu/${BASE_VMID}" purge=1 destroy-unreferenced-disks=1
}

case "${1:-}" in
  delete)
    if [ "${TEMPORARY_BASE}" != "true" ]; then
      info "temporary_base = false: VM ${BASE_VMID} kept"
      exit 0
    fi
    delete_base
    ;;
  create)
    [ "${TEMPORARY_BASE}" = "true" ] || error "temporary_base = false: the base step must not run (clone base_vm_id directly)"
    info "fingerprint of ${DEBIAN_IMAGE} (${DEBIAN_URL_BASE}/SHA512SUMS)"
    fingerprint="$(curl -fsSL --connect-timeout 15 "${DEBIAN_URL_BASE}/SHA512SUMS" |
      awk -v f="${DEBIAN_IMAGE}" '$2 == f || $2 == "*" f { print $1 }')"
    [[ "${fingerprint}" =~ ^[0-9a-f]{128}$ ]] || error "fingerprint of ${DEBIAN_IMAGE} not found in SHA512SUMS"
    # Nom sur le stockage : publication + début de l'empreinte. « latest » change de
    # contenu sans changer de nom ; ainsi une nouvelle publication est retéléchargée et
    # une image déjà présente (même empreinte) est réutilisée.
    image_file="${DEBIAN_IMAGE%.qcow2}-${fingerprint:0:12}.qcow2"
    volid="${IMPORT_STORAGE}:import/${image_file}"

    if api GET "/nodes/${NODE}/storage/${IMPORT_STORAGE}/content" content=import |
      jq -e --arg v "${volid}" 'any(.[]; .volid == $v)' >/dev/null; then
      info "image already present: ${volid}"
    else
      info "download by Proxmox to ${volid} (SHA512 checked by Proxmox)"
      task POST "/nodes/${NODE}/storage/${IMPORT_STORAGE}/download-url" \
        content=import "filename=${image_file}" "url=${DEBIAN_URL_BASE}/${DEBIAN_IMAGE}" \
        checksum-algorithm=sha512 "checksum=${fingerprint}"
    fi

    delete_base

    network="virtio,bridge=${BRIDGE},firewall=0"
    [ -n "${VLAN}" ] && network="${network},tag=${VLAN}"
    pool_arg=()
    [ -n "${POOL}" ] && pool_arg=("pool=${POOL}")
    info "creating VM ${BASE_VMID} (imported disk on ${DISK_STORAGE})"
    task POST "/nodes/${NODE}/qemu" \
      "vmid=${BASE_VMID}" "name=packer-base-debian" ostype=l26 \
      scsihw=virtio-scsi-single \
      "scsi0=${DISK_STORAGE}:0,import-from=${volid},discard=on,iothread=1" \
      "ide2=${DISK_STORAGE}:cloudinit" boot=order=scsi0 \
      serial0=socket vga=serial0 agent=enabled=1 cores=2 memory=2048 \
      "net0=${network}" "tags=${BASE_TAG}" "${pool_arg[@]}" \
      "description=Base temporaire Packer (infrajector) : ${DEBIAN_URL_BASE}/${DEBIAN_IMAGE}, sha512 ${fingerprint:0:12}. Supprimée en fin de build."
    task POST "/nodes/${NODE}/qemu/${BASE_VMID}/template"
    info "base ${BASE_VMID} ready (template, never started)"
    ;;
  *)
    echo "usage: $0 create|delete" >&2
    exit 2
    ;;
esac
