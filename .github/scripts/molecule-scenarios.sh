#!/usr/bin/env bash
# Usage: molecule-scenarios.sh <event> [base-sha]; prints the molecule scenarios to run as a JSON list.
set -euo pipefail

event=${1:?usage: molecule-scenarios.sh <event> [base-sha]}
base=${2:-}
dir=molecule

# Captured first: a failure inside a process substitution would not stop the script under set -e.
scenarios=$(find "$dir" -mindepth 2 -maxdepth 2 -name molecule.yml -printf '%h\n' | xargs -n1 basename | sort)
mapfile -t all <<< "$scenarios"

list() {
  for s in "$@"; do jq -cn --arg s "$s" '$s'; done | jq -cs .
}

if [[ $event != pull_request ]]; then
  list "${all[@]}"
  exit 0
fi

[[ -n $base ]] || { echo 'pull_request needs a base sha' >&2; exit 1; }
diff=$(git diff --name-only "$base"...HEAD)
mapfile -t changed <<< "$diff"

for f in "${changed[@]}"; do
  if [[ $f =~ ^((tasks|templates|handlers|defaults|vars|meta|files)/|$dir/(inventory|utils)/|$dir/requirements\.|\.config/molecule/|\.github/(workflows/ci\.yml|scripts/molecule-)) ]]; then
    list "${all[@]}"
    exit 0
  fi
done

# A scenario also runs when another scenario it reads from (../<name>/) changed.
selected=()
for s in "${all[@]}"; do
  for f in "${changed[@]}"; do
    if [[ $f =~ ^$dir/([^/]+)/ ]]; then
      owner=${BASH_REMATCH[1]}
      if [[ $owner == "$s" ]] || grep -qsF "../$owner/" "$dir/$s/converge.yml" "$dir/$s/verify.yml"; then
        selected+=("$s"); break
      fi
    fi
  done
done

list "${selected[@]+"${selected[@]}"}"
