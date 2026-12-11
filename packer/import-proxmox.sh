#!/usr/bin/env bash
# Importe le qcow2 neutre (build-qemu.sh) comme modèle Proxmox pour tofu/proxmox
# (template_vm_id, défaut 9100), par SSH sur le nœud.
# N'efface rien par défaut. --replace-previous ne supprime que le VMID cible, et
# seulement si c'est un modèle étiqueté injecteur-image.
#
# Usage (après « source local/env-proxmox », avec PVE_SSH_HOST défini) :
#   ./import-proxmox.sh [--dry-run] [--vmid 9100] [--replace-previous] FILE.qcow2
set -euo pipefail

replace_previous=false
dry_run=false
image_name=""
opt_ssh_host=""
opt_ssh_user=""
opt_ssh_port=""
opt_ssh_key=""
opt_node=""
opt_vmid=""
opt_storage=""
opt_import_storage=""
opt_bridge=""
opt_vlan=""
opt_import_path=""

usage() {
  echo "usage: $0 [--dry-run] [--replace-previous] [--name NAME] [--ssh-host HOST] [--ssh-user USER] [--ssh-port PORT] [--ssh-key FILE] [--node NODE] [--vmid VMID] [--storage STORAGE] [--import-storage STORAGE] [--import-path DIR] [--bridge BRIDGE] [--vlan VLAN] FILE.qcow2" >&2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --replace-previous) replace_previous=true; shift ;;
    --dry-run) dry_run=true; shift ;;
    --name) image_name="${2:?--name needs a value}"; shift 2 ;;
    --ssh-host) opt_ssh_host="${2:?--ssh-host needs a value}"; shift 2 ;;
    --ssh-user) opt_ssh_user="${2:?--ssh-user needs a value}"; shift 2 ;;
    --ssh-port) opt_ssh_port="${2:?--ssh-port needs a value}"; shift 2 ;;
    --ssh-key) opt_ssh_key="${2:?--ssh-key needs a value}"; shift 2 ;;
    --node) opt_node="${2:?--node needs a value}"; shift 2 ;;
    --vmid) opt_vmid="${2:?--vmid needs a value}"; shift 2 ;;
    --storage) opt_storage="${2:?--storage needs a value}"; shift 2 ;;
    --import-storage) opt_import_storage="${2:?--import-storage needs a value}"; shift 2 ;;
    --import-path) opt_import_path="${2:?--import-path needs a value}"; shift 2 ;;
    --bridge) opt_bridge="${2:?--bridge needs a value}"; shift 2 ;;
    --vlan) opt_vlan="${2:?--vlan needs a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) echo "ERROR: unknown option $1" >&2; usage; exit 1 ;;
    *) break ;;
  esac
done

if [ $# -lt 1 ]; then
  usage
  echo "ERROR: missing FILE.qcow2" >&2
  exit 1
fi
file="$1"
[ -f "${file}" ] || { echo "ERROR: ${file} not found" >&2; exit 1; }
case "${file}" in
  *.qcow2) ;;
  *) echo "ERROR: ${file} is not a .qcow2 file" >&2; exit 1 ;;
esac

need_cmd() { command -v "$1" >/dev/null || { echo "ERROR: $1 is required" >&2; exit 1; }; }
need_cmd ssh
need_cmd scp
need_cmd sha256sum
need_cmd python3

# Connexion et matériel : options, sinon environnement, sinon défauts (comme Packer / OpenTofu).
ssh_host="${opt_ssh_host:-${PVE_SSH_HOST:-}}"
ssh_user="${opt_ssh_user:-${PVE_SSH_USER:-root}}"
ssh_port="${opt_ssh_port:-${PVE_SSH_PORT:-22}}"
ssh_key="${opt_ssh_key:-${PVE_SSH_KEY:-}}"
node="${opt_node:-${PVE_NODE:-${NODE:-pve1}}}"
vmid="${opt_vmid:-${PVE_VMID:-${IMAGE_VMID:-9100}}}"
disk_storage="${opt_storage:-${PVE_STORAGE:-${DISK_STORAGE:-local-lvm}}}"
import_storage="${opt_import_storage:-${PVE_IMPORT_STORAGE:-${IMPORT_STORAGE:-local}}}"
bridge="${opt_bridge:-${PVE_BRIDGE:-${BRIDGE:-vmbr0}}}"
vlan="${opt_vlan:-${PVE_VLAN:-${VLAN:-}}}"
import_path_override="${opt_import_path:-${PVE_IMPORT_PATH:-}}"

if [ -z "${ssh_host}" ]; then
  echo "ERROR: set PVE_SSH_HOST or pass --ssh-host (the Proxmox node that will hold the template, e.g. pve.example.org)" >&2
  exit 1
fi
[[ "${vmid}" =~ ^[0-9]+$ ]] || { echo "ERROR: VMID must be an integer (got ${vmid})" >&2; exit 1; }
[ "${vmid}" != "9000" ] || { echo "ERROR: VMID 9000 is reserved" >&2; exit 1; }

base="$(basename "${file}")"
base="${base%.qcow2}"
if [ -z "${image_name}" ]; then
  image_name="${base}"
fi
case "${image_name}" in
  aukfood-*)
    echo "ERROR: refusing name ${image_name}: aukfood-* names are never touched" >&2
    exit 1
    ;;
esac

checksum="${file}.sha256"
if [ ! -f "${checksum}" ]; then
  echo "ERROR: ${checksum} not found; refuse to import without a checksum" >&2
  exit 1
fi
echo "Checking ${checksum}"
(cd "$(dirname "${file}")" && sha256sum -c "$(basename "${checksum}")")

ssh_opts=(-o BatchMode=yes -o ConnectTimeout=15)
scp_opts=(-o BatchMode=yes -o ConnectTimeout=15)
if [ -n "${ssh_key}" ]; then
  [ -f "${ssh_key}" ] || { echo "ERROR: SSH key file not found" >&2; exit 1; }
  ssh_opts+=(-i "${ssh_key}")
  scp_opts+=(-i "${ssh_key}")
fi
if [ "${ssh_port}" != "22" ]; then
  ssh_opts+=(-p "${ssh_port}")
  scp_opts+=(-P "${ssh_port}")
fi
ssh_target="${ssh_user}@${ssh_host}"

# Lecture sur le nœud (aussi en --dry-run, pour les garde-fous).
remote_read() {
  # shellcheck disable=SC2029
  ssh "${ssh_opts[@]}" "${ssh_target}" "$@"
}

# Commande qui modifie le nœud : affichée seulement en --dry-run.
remote_mutate() {
  if ${dry_run}; then
    printf 'DRY-RUN: ssh %s %s\n' "${ssh_target}" "$*"
    return 0
  fi
  # shellcheck disable=SC2029
  ssh "${ssh_opts[@]}" "${ssh_target}" "$@"
}

echo "Connecting to ${ssh_target} (node ${node}, VMID ${vmid}, storage ${disk_storage}, import ${import_storage}, bridge ${bridge})"

# Le SSH doit cibler le nœud qui hébergera le modèle (import-from est local au nœud).
# shellcheck disable=SC2016
local_node="$(remote_read 'basename "$(readlink -f /etc/pve/local)"')"
local_node="${local_node//$'\r'/}"
local_node="${local_node#"${local_node%%[![:space:]]*}"}"
local_node="${local_node%"${local_node##*[![:space:]]}"}"
if [ -z "${local_node}" ]; then
  echo "ERROR: ${ssh_host} does not look like a Proxmox node (/etc/pve/local missing)" >&2
  exit 1
fi
if [ "${local_node}" != "${node}" ]; then
  echo "ERROR: SSH host is node ${local_node}, but PVE_NODE/--node is ${node}; PVE_SSH_HOST must be that node" >&2
  exit 1
fi

# Stockage d'import : contenu « import » obligatoire ; chemin lu dans Proxmox sauf si
# PVE_IMPORT_PATH / --import-path est donné.
storage_json="$(remote_read "pvesh get /storage/${import_storage} --output-format json")"
storage_path="$(
  printf '%s' "${storage_json}" | python3 -c '
import json, sys
d = json.load(sys.stdin)
if isinstance(d, dict) and isinstance(d.get("data"), dict):
    d = d["data"]
content = d.get("content") or ""
if isinstance(content, list):
    kinds = {str(x) for x in content}
else:
    kinds = {x.strip() for x in str(content).split(",") if x.strip()}
if kinds and "import" not in kinds:
    sys.stderr.write("ERROR: storage %s does not have the import content type (Proxmox 8.4+: pvesm set STORAGE --content <current>,import)\n" % (d.get("storage") or "",))
    sys.exit(2)
print((d.get("path") or "").rstrip("/"))
'
)" || exit 1
if [ -n "${import_path_override}" ]; then
  import_dir="${import_path_override}"
elif [ -n "${storage_path}" ]; then
  import_dir="${storage_path}/import"
else
  echo "ERROR: storage ${import_storage} has no path; set PVE_IMPORT_PATH or --import-path (directory that holds import/)" >&2
  exit 1
fi

remote_file="${import_dir%/}/${base}.qcow2"
volid="${import_storage}:import/${base}.qcow2"
echo "Import directory on ${node}: ${import_dir} (volid ${volid})"

# Garde-fous : VMID existant, modèle + étiquette injecteur-image, pas aukfood-*, nom libre.
resources_json="$(remote_read "pvesh get /cluster/resources --type vm --output-format json")"
safety="$(
  printf '%s' "${resources_json}" | python3 -c '
import json, sys
vmid = int(sys.argv[1])
want_name = sys.argv[2]
node = sys.argv[3]
data = json.load(sys.stdin)
items = data["data"] if isinstance(data, dict) and "data" in data else data
found = None
same_name = []
for it in items or []:
    if it.get("vmid") == vmid:
        found = it
    if it.get("name") == want_name and it.get("vmid") != vmid:
        same_name.append(it)
if same_name:
    other = ", ".join("VMID %s on %s" % (it.get("vmid"), it.get("node")) for it in same_name)
    sys.stderr.write("ERROR: name %s already used by %s; choose another --name or --vmid\n" % (want_name, other))
    sys.exit(4)
if not found:
    print("ABSENT")
    sys.exit(0)
name = found.get("name") or ""
if name.startswith("aukfood-"):
    sys.stderr.write("ERROR: VMID %s is named %s: aukfood-* names are never touched\n" % (vmid, name))
    sys.exit(5)
vm_node = found.get("node") or ""
if vm_node and vm_node != node:
    sys.stderr.write("ERROR: VMID %s lives on node %s, not %s; refusing to touch a VM on another node\n" % (vmid, vm_node, node))
    sys.exit(6)
is_template = str(found.get("template")).lower() in ("1", "true")
print("PRESENT")
print(name)
print(vm_node)
print(found.get("tags") or "")
print("1" if is_template else "0")
print(found.get("type") or "")
' "${vmid}" "${image_name}" "${node}"
)" || exit 1

existing_state="$(printf '%s\n' "${safety}" | sed -n '1p')"
if [ "${existing_state}" = "PRESENT" ]; then
  existing_name="$(printf '%s\n' "${safety}" | sed -n '2p')"
  existing_tags="$(printf '%s\n' "${safety}" | sed -n '4p')"
  existing_template="$(printf '%s\n' "${safety}" | sed -n '5p')"
  # cluster/resources n'a pas toujours tags/template : compléter avec qm config (échec fermé).
  if [ -z "${existing_tags}" ] || [ "${existing_template}" != "1" ]; then
    cfg="$(remote_read "qm config ${vmid}")"
    cfg_tags="$(printf '%s\n' "${cfg}" | awk -F': ' '/^tags:/{print $2; exit}')"
    cfg_template="$(printf '%s\n' "${cfg}" | awk '/^template:/{print $2; exit}')"
    [ -n "${cfg_tags}" ] && existing_tags="${cfg_tags}"
    [ "${cfg_template}" = "1" ] && existing_template="1"
    [ -z "${existing_name}" ] && existing_name="$(printf '%s\n' "${cfg}" | awk -F': ' '/^name:/{print $2; exit}')"
  fi
  case "${existing_name}" in
    aukfood-*)
      echo "ERROR: VMID ${vmid} is named ${existing_name}: aukfood-* names are never touched" >&2
      exit 1
      ;;
  esac
  # Étiquettes Proxmox : séparées par « ; », espaces possibles.
  has_injecteur_tag=false
  IFS=';' read -r -a tag_arr <<< "${existing_tags}"
  for t in "${tag_arr[@]}"; do
    t="${t#"${t%%[![:space:]]*}"}"
    t="${t%"${t##*[![:space:]]}"}"
    if [ "${t}" = "injecteur-image" ]; then
      has_injecteur_tag=true
    fi
  done
  if ! ${replace_previous}; then
    echo "ERROR: VMID ${vmid} already exists (name ${existing_name}); this script will not overwrite it. After switching template_vm_id in your tfvars, rerun with --replace-previous only if it is a template tagged injecteur-image." >&2
    exit 1
  fi
  if [ "${existing_template}" != "1" ] || ! ${has_injecteur_tag}; then
    echo "ERROR: VMID ${vmid} exists (name ${existing_name}, tags ${existing_tags:-none}) but is not a template tagged injecteur-image; --replace-previous refused, nothing deleted" >&2
    exit 1
  fi
  echo "Deleting previous template ${vmid} (${existing_name}, --replace-previous)"
  remote_mutate "qm destroy ${vmid} --purge 1 --destroy-unreferenced-disks 1"
elif [ "${existing_state}" != "ABSENT" ]; then
  echo "ERROR: unexpected safety state: ${existing_state}" >&2
  exit 1
fi

network="virtio,bridge=${bridge},firewall=0"
if [ -n "${vlan}" ]; then
  network="${network},tag=${vlan}"
fi

sha_head="$(awk '{print substr($1,1,12)}' "${checksum}")"
description="Imported injector image (infrajector) from ${base}.qcow2, sha256 ${sha_head}."

# Le qcow2 copié sur le nœud est supprimé même en cas d'échec.
copied=false
cleanup_remote() {
  if ${copied} && ! ${dry_run}; then
    # shellcheck disable=SC2029
    ssh "${ssh_opts[@]}" "${ssh_target}" "rm -f -- $(printf '%q' "${remote_file}")" || true
  fi
}
trap cleanup_remote EXIT

echo "Creating import directory if needed"
remote_mutate "mkdir -p -- $(printf '%q' "${import_dir}")"

if ${dry_run}; then
  printf 'DRY-RUN: scp %s %s:%s\n' "${file}" "${ssh_target}" "${remote_file}"
else
  echo "Copying $(basename "${file}") to ${ssh_target}:${remote_file}"
  scp "${scp_opts[@]}" "${file}" "${ssh_target}:${remote_file}"
  copied=true
fi

echo "Creating VM ${vmid} (${image_name}) from ${volid}"
remote_mutate "qm create ${vmid} --name $(printf '%q' "${image_name}") --ostype l26 --scsihw virtio-scsi-single --scsi0 $(printf '%q' "${disk_storage}:0,import-from=${volid},discard=on,iothread=1") --ide2 $(printf '%q' "${disk_storage}:cloudinit") --boot order=scsi0 --serial0 socket --vga serial0 --agent enabled=1 --cores 2 --memory 2048 --net0 $(printf '%q' "${network}") --tags 'template;injecteur-image;packer' --description $(printf '%q' "${description}")"

echo "Converting VM ${vmid} to a template"
remote_mutate "qm template ${vmid}"

echo "Removing copied qcow2 ${remote_file}"
remote_mutate "rm -f -- $(printf '%q' "${remote_file}")"
copied=false

if ${dry_run}; then
  echo "DRY-RUN complete. No template was created. Would import ${image_name} as VMID ${vmid} on ${node}."
  exit 0
fi

echo "Imported template ${image_name} (VMID ${vmid}) on ${node}."
echo "Use template_vm_id = ${vmid} in your tfvars (default 9100)."
