#!/usr/bin/env bash
# Read-only package/tool audit plus real GRUB target probes; installs nothing.
set -uo pipefail

required_commands=(apt-cache dpkg-query xorriso objdump file grub-mkstandalone grub-mkimage grub-mkrescue mformat mcopy)
required_packages=(xorriso binutils file grub-common grub-pc-bin grub-efi-ia32-bin grub-efi-amd64-bin mtools)
missing_commands=0
missing_packages=0
unavailable_candidates=0
target_failures=0

printf '%s\n' 'VIS OS Aurora 93 PRO X — BUILD ENVIRONMENT AUDIT'
printf 'Host architecture: %s\n' "$(uname -m 2>/dev/null || printf unknown)"
printf 'Userspace bits: %s\n' "$(getconf LONG_BIT 2>/dev/null || printf unknown)"
printf '%s\n' 'This audit is read-only: it does not install packages or build an ISO.'

printf '\n[Commands]\n'
for cmd in "${required_commands[@]}"; do
  if path="$(command -v "$cmd" 2>/dev/null)"; then
    printf '[FOUND] %s -> %s\n' "$cmd" "$path"
  else
    printf '[MISSING] %s\n' "$cmd"
    missing_commands=$((missing_commands + 1))
  fi
done

printf '\n[Package installation state]\n'
if command -v dpkg-query >/dev/null 2>&1; then
  for pkg in "${required_packages[@]}"; do
    status="$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)"
    if [[ "$status" == 'install ok installed' ]]; then
      printf '[INSTALLED] %s\n' "$pkg"
    else
      printf '[NOT INSTALLED] %s (%s)\n' "$pkg" "${status:-no package record}"
      missing_packages=$((missing_packages + 1))
    fi
  done
else
  printf '[UNKNOWN] dpkg-query unavailable; cannot inspect package installation state.\n'
  missing_packages=${#required_packages[@]}
fi

printf '\n[APT candidate metadata]\n'
if command -v apt-cache >/dev/null 2>&1; then
  for pkg in "${required_packages[@]}"; do
    policy="$(apt-cache policy "$pkg" 2>&1 || true)"
    candidate="$(awk '$1 == "Candidate:" { print $2; found=1; exit } END { if (!found) exit 1 }' <<< "$policy" 2>/dev/null || true)"
    if [[ -n "$candidate" && "$candidate" != '(none)' ]]; then
      printf '[CANDIDATE] %s: %s\n' "$pkg" "$candidate"
    else
      printf '[NO CANDIDATE / UNKNOWN] %s\n' "$pkg"
      unavailable_candidates=$((unavailable_candidates + 1))
    fi
  done
else
  printf '[UNKNOWN] apt-cache unavailable; package candidates were not checked.\n'
  unavailable_candidates=${#required_packages[@]}
fi

probe_grub_target() {
  local target="$1" expected="$2" output="$3" config="$4" actual
  if ! grub-mkstandalone --format="$target" --output="$output" --modules=normal \
      "boot/grub/grub.cfg=$config" >/dev/null 2>&1 || [[ ! -s "$output" ]]; then
    printf '[UNAVAILABLE] GRUB target %s could not produce a non-empty image.\n' "$target"
    target_failures=$((target_failures + 1))
    return
  fi
  if [[ "$expected" == raw ]]; then
    printf '[SUPPORTED] GRUB target %s produced a non-empty BIOS core candidate.\n' "$target"
    return
  fi
  actual="$(objdump -f "$output" 2>/dev/null | awk '/file format/ { print $NF; exit }')"
  if [[ "$actual" == "$expected" ]]; then
    printf '[SUPPORTED] GRUB target %s -> %s\n' "$target" "$actual"
  else
    printf '[WRONG FORMAT] GRUB target %s -> %s (expected %s)\n' \
      "$target" "${actual:-unknown}" "$expected"
    target_failures=$((target_failures + 1))
  fi
}

printf '\n[GRUB target generation]\n'
if command -v grub-mkstandalone >/dev/null 2>&1 && command -v objdump >/dev/null 2>&1; then
  tmp="$(mktemp -d)" || {
    printf '[ERROR] Could not create temporary directory for GRUB probes.\n'
    target_failures=$((target_failures + 1))
    tmp=''
  }
  if [[ -n "$tmp" ]]; then
    trap 'rm -rf "$tmp"' EXIT
    printf '%s\n' 'set timeout=0' > "$tmp/grub.cfg"
    probe_grub_target i386-pc raw "$tmp/grub-i386-pc.img" "$tmp/grub.cfg"
    probe_grub_target i386-efi pei-i386 "$tmp/BOOTIA32.EFI" "$tmp/grub.cfg"
    probe_grub_target x86_64-efi pei-x86-64 "$tmp/BOOTX64.EFI" "$tmp/grub.cfg"
  fi
else
  printf '[UNKNOWN] grub-mkstandalone or objdump unavailable; target generation was not tested.\n'
  target_failures=$((target_failures + 1))
fi

printf '\n[Summary]\n'
printf 'Missing commands: %s\n' "$missing_commands"
printf 'Packages not installed: %s\n' "$missing_packages"
printf 'Packages without candidate metadata: %s\n' "$unavailable_candidates"
printf 'GRUB target probe failures: %s\n' "$target_failures"
if (( missing_commands == 0 && missing_packages == 0 && unavailable_candidates == 0 && target_failures == 0 )); then
  printf '%s\n' 'AUDIT: required tools, package metadata, and GRUB targets are present.'
  printf '%s\n' 'This does not prove that a complete ISO can be built or booted.'
  exit 0
fi
printf '%s\n' 'AUDIT: build environment is incomplete or unverified. Do not start the ISO build.'
exit 1
