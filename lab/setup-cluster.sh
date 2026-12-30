#!/bin/bash
# Post-boot: fix /etc/hosts on all nodes and form the 3-node cluster.
# Requires the three lima instances to be up (limactl shell works) and
# SSH-key access from the Mac (injected at image build time).
set -euo pipefail

NODES="lab-pve-1 lab-pve-2 lab-pve-3"
IPS=""
HOSTS=""

for n in $NODES; do
  ip=$(limactl shell "$n" -- hostname -I | awk '{print $1}')
  hn=$(limactl shell "$n" -- hostname)
  echo "$n -> ip=$ip host=$hn"
  IPS="$IPS $ip"
  HOSTS="$HOSTS $hn"
done
set -- $IPS; IP1=$1; IP2=$2; IP3=$3
set -- $HOSTS; H1=$1; H2=$2; H3=$3

echo "=== /etc/hosts"
for n in $NODES; do
  limactl shell "$n" -- sudo sh -c "
    sed -i '/# lab-cluster/d' /etc/hosts
    echo '$IP1 $H1 $H1.internal # lab-cluster' >> /etc/hosts
    echo '$IP2 $H2 $H2.internal # lab-cluster' >> /etc/hosts
    echo '$IP3 $H3 $H3.internal # lab-cluster' >> /etc/hosts
  "
done

echo "=== seed root ssh keys (joining nodes must be authorized on node 1 for pvecm --use_ssh)"
for n in $NODES; do
  limactl shell "$n" -- sudo sh -c 'test -f /root/.ssh/id_rsa || ssh-keygen -q -t rsa -N "" -f /root/.ssh/id_rsa'
done
for n in lab-pve-2 lab-pve-3; do
  key=$(limactl shell "$n" -- sudo cat /root/.ssh/id_rsa.pub)
  limactl shell lab-pve-1 -- sudo sh -c "grep -qF '$key' /etc/pve/priv/authorized_keys || echo '$key' >> /etc/pve/priv/authorized_keys"
done

echo "=== seed ssh known_hosts (root, on each node)"
for n in $NODES; do
  for m in "$IP1" "$IP2" "$IP3"; do
    limactl shell "$n" -- sudo sh -c "ssh-keyscan -H $m >> /root/.ssh/known_hosts 2>/dev/null" || true
  done
done

limactl shell lab-pve-1 -- sudo pvecm status >/dev/null 2>&1 && {
  echo "cluster already exists, skipping create"
} || {
  echo "=== pvecm create (node 1)"
  limactl shell lab-pve-1 -- sudo pvecm create lab --link0 "$IP1"
}

for pair in "lab-pve-2 $IP2" "lab-pve-3 $IP3"; do
  set -- $pair
  if limactl shell "$1" -- sudo pvecm status >/dev/null 2>&1; then
    echo "=== $1 already in cluster, skipping"
  else
    echo "=== pvecm add ($1)"
    limactl shell "$1" -- sudo pvecm add "$IP1" --use_ssh --link0 "$2"
  fi
done

echo "=== status"
sleep 3
limactl shell lab-pve-1 -- sudo pvecm status
