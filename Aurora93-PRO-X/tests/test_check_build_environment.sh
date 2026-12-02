#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
audit="$script_dir/../scripts/check_build_environment.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mockbin="$tmp/mockbin"
mkdir -p "$mockbin"

for cmd in xorriso file grub-mkimage grub-mkrescue mformat mcopy; do
  cat > "$mockbin/$cmd" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
  chmod +x "$mockbin/$cmd"
done

cat > "$mockbin/apt-cache" <<'MOCK'
#!/usr/bin/env bash
pkg="${@: -1}"
if [[ "${MOCK_NO_CANDIDATE:-}" == "$pkg" ]]; then
  printf '%s\n' "$pkg:" '  Installed: (none)' '  Candidate: (none)'
else
  printf '%s\n' "$pkg:" '  Installed: 1.0' '  Candidate: 1.0'
fi
MOCK

cat > "$mockbin/dpkg-query" <<'MOCK'
#!/usr/bin/env bash
pkg="${@: -1}"
if [[ "${MOCK_NOT_INSTALLED:-}" == "$pkg" ]]; then
  printf '%s\n' 'deinstall ok config-files'
else
  printf '%s\n' 'install ok installed'
fi
MOCK

cat > "$mockbin/grub-mkstandalone" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
format="" output=""
for arg in "$@"; do
  case "$arg" in
    --format=*) format="${arg#*=}" ;;
    --output=*) output="${arg#*=}" ;;
  esac
done
[[ -n "$format" && -n "$output" ]]
[[ "${MOCK_FAIL_TARGET:-}" != "$format" ]]
printf '%s\n' "$format" > "$output"
MOCK

cat > "$mockbin/objdump" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
format="$(cat "${@: -1}")"
case "${MOCK_WRONG_FORMAT:-$format}" in
  i386-efi) actual="pei-i386" ;;
  x86_64-efi) actual="pei-x86-64" ;;
  pei-i386|pei-x86-64) actual="${MOCK_WRONG_FORMAT}" ;;
  *) exit 1 ;;
esac
printf 'file format %s\n' "$actual"
MOCK

chmod +x "$mockbin/apt-cache" "$mockbin/dpkg-query" "$mockbin/grub-mkstandalone" "$mockbin/objdump"

run_audit() {
  env PATH="$mockbin:$PATH" \
    MOCK_NO_CANDIDATE="${MOCK_NO_CANDIDATE:-}" \
    MOCK_NOT_INSTALLED="${MOCK_NOT_INSTALLED:-}" \
    MOCK_FAIL_TARGET="${MOCK_FAIL_TARGET:-}" \
    MOCK_WRONG_FORMAT="${MOCK_WRONG_FORMAT:-}" \
    bash "$audit"
}

run_audit > "$tmp/ok.log"
grep -q '^\[SUPPORTED\] GRUB target i386-pc produced a non-empty BIOS core candidate\.' "$tmp/ok.log"
grep -q '^\[SUPPORTED\] GRUB target i386-efi -> pei-i386$' "$tmp/ok.log"
grep -q '^\[SUPPORTED\] GRUB target x86_64-efi -> pei-x86-64$' "$tmp/ok.log"
grep -q '^AUDIT: required tools, package metadata, and GRUB targets are present\.$' "$tmp/ok.log"
printf '[PASS] installed packages, candidates, and all three GRUB targets are accepted\n'

if MOCK_FAIL_TARGET=i386-efi run_audit > "$tmp/no-ia32.log" 2>&1; then
  echo '[FAIL] missing IA32 GRUB target was accepted' >&2
  exit 1
fi
grep -q 'GRUB target i386-efi could not produce' "$tmp/no-ia32.log"
printf '[PASS] unavailable IA32 GRUB target is rejected\n'

if MOCK_NO_CANDIDATE=grub-efi-ia32-bin run_audit > "$tmp/no-candidate.log" 2>&1; then
  echo '[FAIL] package without an APT candidate was accepted' >&2
  exit 1
fi
grep -Fq '[NO CANDIDATE / UNKNOWN] grub-efi-ia32-bin' "$tmp/no-candidate.log"
printf '[PASS] package without an APT candidate is rejected\n'

if MOCK_NOT_INSTALLED=grub-pc-bin run_audit > "$tmp/not-installed.log" 2>&1; then
  echo '[FAIL] uninstalled required package was accepted' >&2
  exit 1
fi
grep -Fq '[NOT INSTALLED] grub-pc-bin' "$tmp/not-installed.log"
printf '[PASS] uninstalled required package is rejected\n'

if MOCK_WRONG_FORMAT=pei-x86-64 run_audit > "$tmp/wrong-format.log" 2>&1; then
  echo '[FAIL] wrong IA32 EFI machine format was accepted' >&2
  exit 1
fi
grep -Fq 'GRUB target i386-efi -> pei-x86-64 (expected pei-i386)' "$tmp/wrong-format.log"
printf '[PASS] wrong IA32 EFI machine format is rejected\n'

printf '%s\n' 'PASS: all check_build_environment.sh regression tests passed.'
