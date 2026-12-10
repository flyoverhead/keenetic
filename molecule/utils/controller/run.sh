#!/bin/sh
# Runs molecule from a container on the test network: Docker Desktop on macOS
# does not route to container IPs. Usage: run.sh <scenario> [molecule command [args]]
set -eu

scenario=${1:?usage: run.sh <base|xray|pxe> [test|converge|verify|destroy]}
command=${2:-test}
if [ $# -ge 2 ]; then shift 2; else shift $#; fi
root=$(git rev-parse --show-toplevel)
vars="$root/molecule/inventory/group_vars/keenetic.yml"
network=$(awk '/^  name:/ {print $2; exit}' "$vars")
subnet=$(awk '/^  subnet:/ {print $2}' "$vars")
ip_range=$(awk '/^  ip_range:/ {print $2}' "$vars")

docker build -q -f "$root/molecule/utils/controller/Dockerfile" \
  -t molecule-keenetic-controller:local "$root/molecule" >/dev/null
docker network inspect "$network" >/dev/null 2>&1 \
  || docker network create --subnet "$subnet" --ip-range "$ip_range" "$network" >/dev/null

# Mounted as .../keenetic: roles_path is the parent, so the role resolves by name.
exec docker run --rm -t --network "$network" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$root:/src/keenetic" \
  -w /src/keenetic \
  -v molecule-keenetic-ansible:/root/.ansible \
  -v molecule-keenetic-ssh:/root/.ssh \
  molecule-keenetic-controller:local sh -ec '
    git config --global --add safe.directory /src/keenetic
    ansible-galaxy collection install -r molecule/requirements.yml >/dev/null
    scenario=$1 command=$2; shift 2
    molecule "$command" -s "$scenario" "$@"' sh "$scenario" "$command" "$@"
