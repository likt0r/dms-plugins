#!/usr/bin/env bash
# Builds the release artifact: dist/dms-plugins-<version>.tar.gz + .sha256.
#
#   scripts/build.sh            version from version.txt plus the commit
#   scripts/build.sh 1.4.0      explicit version (a leading "v" is dropped)
#
# Contents: every plugin directory (one with a plugin.json), themes/ and the
# top-level README, as tracked by git -- without tests/ and tools/, which
# are for development only. Installing is unpacking the tarball and linking
# a plugin directory into ~/.config/DankMaterialShell/plugins/.
#
# The tarball is reproducible: same commit, same bytes (sorted entries,
# commit time as mtime, numeric owner 0, gzip without a timestamp).
set -euo pipefail

cd "$(dirname "$0")/.."

version="${1:-}"
if [[ -z $version ]]; then
  version="$(tr -d '[:space:]' < version.txt)-dev+$(git rev-parse --short HEAD)"
fi
version="${version#v}"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$ ]] \
  || { echo "error: '$version' is not a semantic version" >&2; exit 1; }

name="dms-plugins-$version"
mkdir -p dist
rm -f dist/dms-plugins-*.tar.gz dist/dms-plugins-*.tar.gz.sha256
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT

mapfile -t plugins < <(git ls-files '*/plugin.json' | xargs -n1 dirname | sort)
[[ ${#plugins[@]} -gt 0 ]] || { echo "error: no plugin directories found" >&2; exit 1; }

# git ls-files keeps out everything untracked (caches, venvs, local secrets).
mkdir -p "$staging/$name"
git ls-files -z -- README.md themes "${plugins[@]}" \
  | grep -zvE '/(tests|tools)/' \
  | xargs -0 cp --parents -t "$staging/$name"
printf '%s\n' "$version" > "$staging/$name/VERSION"

mtime=$(git log -1 --format=%cI)
tar --sort=name --mtime="$mtime" --owner=0 --group=0 --numeric-owner \
  --mode='u+rwX,go+rX,go-w' -C "$staging" -cf - "$name" \
  | gzip -n -9 > "dist/$name.tar.gz"
(cd dist && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")

echo "built dist/$name.tar.gz (${#plugins[@]} plugins)"
cat "dist/$name.tar.gz.sha256"
