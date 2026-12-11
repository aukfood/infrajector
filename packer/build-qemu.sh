#!/usr/bin/env bash
# Construit l'image neutre des injecteurs (QEMU, qcow2 compressé) depuis l'image
# officielle Debian 13 genericcloud.
# Réutilise packer/scripts/provision.sh (même contenu que Proxmox et packer/ovh).
#
# Usage :
#   ./build-qemu.sh ~/infrajector/local/qemu.pkrvars.hcl
#   ./build-qemu.sh --validate ~/infrajector/local/qemu.pkrvars.hcl
#   ./build-qemu.sh --raw ~/infrajector/local/qemu.pkrvars.hcl
#   ./build-qemu.sh --tcg ...   # sans KVM (très lent)
set -euo pipefail

validate=false
also_raw=false
accelerator=""
while [ $# -gt 0 ]; do
  case "$1" in
    --validate) validate=true; shift ;;
    --raw) also_raw=true; shift ;;
    --tcg) accelerator="tcg"; shift ;;
    --) shift; break ;;
    -*)
      # Options Packer restantes (-var, -only, …) après le fichier de variables.
      break
      ;;
    *) break ;;
  esac
done

var_file="${1:?usage: $0 [--validate] [--raw] [--tcg] FILE.pkrvars.hcl [packer options]}"
shift
[ -f "${var_file}" ] || { echo "ERROR: ${var_file} not found" >&2; exit 1; }
# Chemin absolu avant tout cd : un fichier relatif est résolu depuis le répertoire d'appel.
var_file="$(realpath "${var_file}")"
cd "$(dirname "$0")"

need_cmd() { command -v "$1" >/dev/null || { echo "ERROR: $1 is required" >&2; exit 1; }; }
need_cmd packer
need_cmd qemu-system-x86_64
need_cmd qemu-img
need_cmd ssh-keygen
# Packer fabrique le CD cidata avec l'un de ces outils.
if ! command -v xorriso >/dev/null && ! command -v mkisofs >/dev/null && ! command -v genisoimage >/dev/null; then
  echo "ERROR: xorriso, mkisofs or genisoimage is required (NoCloud cidata ISO)" >&2
  exit 1
fi

if ! ${validate}; then
  if [ "${accelerator}" = "tcg" ]; then
    echo "WARNING: accelerator=tcg (no KVM); the build will be very slow." >&2
  elif [ ! -e /dev/kvm ]; then
    echo "ERROR: /dev/kvm not found. Join the kvm group (and log in again), or rerun with --tcg (very slow)." >&2
    exit 1
  elif [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
    echo "ERROR: /dev/kvm is not read-write for this user. Add the account to the kvm group and log in again, or rerun with --tcg (very slow)." >&2
    exit 1
  fi
fi

# Dossier final : local/images s'il existe un local/ à côté du dépôt, sinon packer/qemu/output.
# Packer exige un dossier de sortie inexistant ou vide : écriture dans un
# sous-dossier temporaire, puis déplacement du qcow2 dans le dossier final
# (injector-debian13.qcow2 par défaut ; un build remplace le fichier déjà présent).
repo_root="$(cd .. && pwd)"
if [ -d "${repo_root}/local" ]; then
  images_directory="${repo_root}/local/images"
else
  images_directory="$(pwd)/qemu/output"
fi
mkdir -p "${images_directory}"
output_directory="$(mktemp -u "${images_directory}/.packer-build-XXXXXX")"

extra_vars=()
[ -n "${accelerator}" ] && extra_vars+=(-var "accelerator=${accelerator}")
extra_vars+=(-var "output_directory=${output_directory}")

# Clé temporaire pour le seed NoCloud, sauf si les deux chemins/valeurs sont déjà fournis.
key_dir=""
cleanup() { [ -n "${key_dir}" ] && rm -rf "${key_dir}"; }
trap cleanup EXIT

need_generated_key=true
if grep -Eq '^[[:space:]]*ssh_private_key[[:space:]]*=' "${var_file}" && \
   grep -Eq '^[[:space:]]*ssh_public_key[[:space:]]*=' "${var_file}"; then
  need_generated_key=false
fi
if ${need_generated_key}; then
  key_dir="$(mktemp -d /tmp/infrajector-qemu-XXXXXX)"
  chmod 700 "${key_dir}"
  ssh-keygen -t ed25519 -N "" -f "${key_dir}/id_ed25519" -C "packer-qemu-build" >/dev/null
  extra_vars+=(-var "ssh_private_key=${key_dir}/id_ed25519")
  extra_vars+=(-var "ssh_public_key=$(cat "${key_dir}/id_ed25519.pub")")
fi

cd qemu
if ${validate}; then
  packer init -upgrade=false .
  packer validate -var-file="${var_file}" "${extra_vars[@]}" "$@" .
  echo "packer validate OK"
  exit 0
fi

packer init -upgrade=false .
packer build -var-file="${var_file}" "${extra_vars[@]}" "$@" .

# Déplacer le qcow2 (nom fixe) dans le dossier final, en remplaçant l'éventuel fichier déjà présent, puis le sha256 à côté.
built="$(find "${output_directory}" -maxdepth 1 -type f -name '*.qcow2' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2- || true)"
if [ -z "${built}" ] || [ ! -f "${built}" ]; then
  echo "ERROR: no qcow2 in ${output_directory}" >&2
  exit 1
fi
qcow2="${images_directory}/$(basename "${built}")"
if [ -e "${qcow2}" ] || [ -e "${qcow2}.sha256" ]; then
  echo "Replacing ${qcow2}"
  rm -f "${qcow2}" "${qcow2}.sha256"
fi
mv "${built}" "${qcow2}"
rm -rf "${output_directory}"
(cd "$(dirname "${qcow2}")" && sha256sum "$(basename "${qcow2}")" > "$(basename "${qcow2}").sha256")
echo "Wrote ${qcow2} and ${qcow2}.sha256"

if ${also_raw}; then
  raw="${qcow2%.qcow2}.raw"
  rm -f "${raw}" "${raw}.sha256"
  qemu-img convert -p -f qcow2 -O raw "${qcow2}" "${raw}"
  (cd "$(dirname "${raw}")" && sha256sum "$(basename "${raw}")" > "$(basename "${raw}").sha256")
  echo "Wrote ${raw} and ${raw}.sha256"
fi
