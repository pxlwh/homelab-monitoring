#!/bin/sh
# Proxmox LXC running/total + ZFS snapshot count for the Prometheus
# node_exporter textfile collector. node_exporter has no idea Proxmox exists,
# so this surfaces container inventory and snapshot growth as metrics you can
# graph and alert on. Atomic tmp+mv so node_exporter never reads a
# half-written file. VMs deliberately not counted (adjust if you want them).
out=/var/lib/prometheus/node-exporter/ct_status.prom
list=$(pct list | tail -n +2)
total=$(printf '%s\n' "$list" | grep -c .)
running=$(printf '%s\n' "$list" | grep -c ' running ')
{
  echo "# HELP pve_ct_running LXC containers in running state"
  echo "# TYPE pve_ct_running gauge"
  echo "pve_ct_running $running"
  echo "# HELP pve_ct_total LXC containers defined"
  echo "# TYPE pve_ct_total gauge"
  echo "pve_ct_total $total"
  echo "# HELP zfs_snapshots_total ZFS snapshots across all pools"
  echo "# TYPE zfs_snapshots_total gauge"
  echo "zfs_snapshots_total $(zfs list -t snapshot -H -o name | wc -l)"
} > "$out.tmp" && mv "$out.tmp" "$out"
