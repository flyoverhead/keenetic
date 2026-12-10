#!/bin/sh
set -eu

modules=/lib/modules/$(uname -r)
mkdir -p "$modules"
for m in xt_comment xt_TPROXY xt_socket; do
  : > "$modules/$m.ko"
done

# The LAN bridge the role reads its address from and attaches TPROXY rules to.
ip link add br0 type bridge
ip addr add 192.0.2.1/24 dev br0
ip link set br0 up

python3 /usr/local/lib/rci.py &

/opt/etc/init.d/rc.unslung start

exec sleep infinity
