#!/bin/bash
# Install ldid for Intel CI without rebuilding the runner's OpenSSL.
# macos-26-intel has no matching Homebrew bottle, and `brew install ldid`
# upgrades openssl@3 from source (~8-12 min). ldid itself builds in seconds.
set -euo pipefail

prefix="${LDID_PREFIX:-/usr/local}"
cache_dir="${LDID_CACHE_DIR:-}"

usable() {
  command -v ldid >/dev/null 2>&1 || return 1
  # ldid exits non-zero with no arguments. A missing dylib fails in dyld first,
  # and that message still contains the word "ldid", so reject loader errors.
  local output
  output="$(ldid 2>&1 || true)"
  [[ "$output" != *"Library not loaded"* && "$output" != *"dyld["* ]] || return 1
  [[ "$output" == *ldid* || "$output" == *Usage* || "$output" == *usage* ]]
}

restore_cache() {
  [[ -n "$cache_dir" && -x "$cache_dir/ldid" && -f "$cache_dir/ldid.sha256" ]] || return 1
  (cd "$cache_dir" && shasum -a 256 -c ldid.sha256)
  mkdir -p "$prefix/bin"
  install -m 0755 "$cache_dir/ldid" "$prefix/bin/ldid"
  if [[ -f "$cache_dir/libs.txt" ]]; then
    while IFS= read -r lib; do
      [[ -n "$lib" && -f "$cache_dir/lib/$(basename "$lib")" ]] || return 1
      mkdir -p "$(dirname "$lib")"
      cp -p "$cache_dir/lib/$(basename "$lib")" "$lib"
    done < "$cache_dir/libs.txt"
  fi
  usable
}

save_cache() {
  [[ -n "$cache_dir" ]] || return 0
  mkdir -p "$cache_dir/lib"
  install -m 0755 "$(command -v ldid)" "$cache_dir/ldid"
  : > "$cache_dir/libs.txt"
  # Keep the exact Homebrew paths ldid was linked against, including opt/libplist.
  if command -v otool >/dev/null; then
    while IFS= read -r lib; do
      case "$lib" in
        /usr/local/*|/opt/homebrew/*)
          [[ -f "$lib" ]] || continue
          cp -p "$lib" "$cache_dir/lib/$(basename "$lib")"
          printf '%s\n' "$lib" >> "$cache_dir/libs.txt"
          ;;
      esac
    done < <(otool -L "$(command -v ldid)" | awk 'NR>1 {print $1}')
  fi
  (cd "$cache_dir" && shasum -a 256 ldid > ldid.sha256)
}

if usable; then
  echo "ldid already usable: $(command -v ldid)"
  save_cache
  exit 0
fi

if restore_cache; then
  echo "Restored verified ldid from cache"
  exit 0
fi

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
export HOMEBREW_NO_ANALYTICS=1

# Prefer the OpenSSL already present on the runner. Rebuilding openssl@3 is the
# slow path observed on macos-26-intel.
if ! brew list --versions libplist >/dev/null 2>&1; then
  brew install libplist
fi
if ! brew list --versions ldid >/dev/null 2>&1; then
  if ! brew install --ignore-dependencies ldid; then
    echo "Fast ldid install failed; falling back to brew install ldid"
    brew install ldid
  fi
fi

if ! usable; then
  echo "ldid is still unusable after install" >&2
  exit 1
fi

save_cache
echo "Installed ldid: $(command -v ldid)"
