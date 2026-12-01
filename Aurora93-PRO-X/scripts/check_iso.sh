#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 path/to/image.iso" >&2
  exit 2
}

[[ $# -eq 1 ]] || usage
iso="$1"
[[ -f "$iso" ]] || { echo "ERROR: ISO not found: $iso" >&2; exit 1; }

for cmd in xorriso objdump file awk; do
  command -v "$cmd" >/dev/null 2>&1 || {
    echo "ERROR: required command is missing: $cmd" >&2
    exit 1
  }
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '%s\n' '== ISO file =='
file "$iso"

printf '%s\n' '== El Torito boot entries =='
if ! xorriso -indev "$iso" -report_el_torito plain >"$tmp/el-torito.txt" 2>&1; then
  cat "$tmp/el-torito.txt" >&2
  echo "ERROR: xorriso could not read the El Torito catalog" >&2
  exit 1
fi
cat "$tmp/el-torito.txt"

# Require exactly one bootable entry for each platform. Merely finding a BIOS
# or UEFI label is insufficient if the catalog marks that entry non-bootable.
get_boot_index() {
  local platform="$1" index
  index="$(awk -v platform="$platform" '
    $1 == "El" && $2 == "Torito" && $3 == "boot" && $4 == "img" &&
      $5 == ":" && $7 == platform && $8 == "y" {
        count++
        value = $6
      }
    END {
      if (count == 1) print value
      else exit 1
    }
  ' "$tmp/el-torito.txt")" || return 1
  [[ "$index" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "$index"
}

bios_index="$(get_boot_index BIOS)" || {
  echo "ERROR: exactly one bootable Legacy BIOS El Torito entry was not found" >&2
  exit 1
}
uefi_index="$(get_boot_index UEFI)" || {
  echo "ERROR: exactly one bootable UEFI El Torito entry was not found" >&2
  exit 1
}

# El Torito images can be hidden and therefore have no ordinary ISO path.
# Ask xorriso to extract boot equipment by catalog entry number instead of
# assuming that every boot image is a visible file in the ISO filesystem.
boot_images_dir="$tmp/boot-images"
mkdir -p "$boot_images_dir"
if ! xorriso -osirrox on -indev "$iso" -extract_boot_images "$boot_images_dir" >/dev/null 2>&1; then
  echo "ERROR: xorriso could not extract El Torito boot images" >&2
  exit 1
fi

verify_boot_image() {
  local label="$1" entry_id="$2" image_type="$3"
  local extracted="$boot_images_dir/eltorito_img${entry_id}_${image_type}.img"
  if [[ ! -s "$extracted" ]]; then
    echo "ERROR: missing or empty $label El Torito boot image for catalog entry $entry_id" >&2
    return 1
  fi
  printf '[OK] %s El Torito image: entry %s (%s)\n' "$label" "$entry_id" "$extracted"
}

printf '%s\n' '== Separate El Torito boot images =='
verify_boot_image BIOS "$bios_index" bios
verify_boot_image UEFI "$uefi_index" uefi

printf '%s\n' '== EFI fallback executable architecture =='
for spec in 'BOOTIA32.EFI:pei-i386' 'BOOTX64.EFI:pei-x86-64'; do
  name="${spec%%:*}"
  expected="${spec#*:}"
  extracted="$tmp/$name"
  if ! xorriso -osirrox on -indev "$iso" -extract "/EFI/BOOT/$name" "$extracted" >/dev/null 2>&1; then
    echo "ERROR: missing or unreadable /EFI/BOOT/$name" >&2
    exit 1
  fi
  if ! format="$(objdump -f "$extracted" 2>/dev/null | awk '/file format/ {print $NF; exit}')"; then
    format=""
  fi
  if [[ "$format" != "$expected" ]]; then
    echo "ERROR: $name has format '${format:-unknown}', expected '$expected'" >&2
    file "$extracted" >&2 || true
    exit 1
  fi
  printf '[OK] %s: %s\n' "$name" "$format"
done

printf '%s\n' 'PASS: ISO has distinct bootable BIOS/UEFI El Torito images and correctly typed IA32/x86-64 EFI fallback binaries.'
