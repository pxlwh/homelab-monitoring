#!/usr/bin/env bash
# Emit ZFS pool capacity/health/scan metrics for the node_exporter textfile
# collector. node_exporter's built-in ZFS collector reports ARC/pool-io stats
# but NOT pool health, capacity, fragmentation, or scrub/resilver progress —
# the things you actually want to alert on. This fills that gap.
#
# Source data: `zpool list -Hp` (machine-readable, bytes) + `zpool status`.
# Columns of `zpool list -Hp`: name size alloc free ckpoint expandsz frag cap dedup health
set -euo pipefail

OUTDIR=/var/lib/prometheus/node-exporter
OUTFILE="${OUTDIR}/zpool.prom"
TMPFILE="$(mktemp "${OUTFILE}.XXXXXX")"
trap 'rm -f "$TMPFILE"' EXIT

{
  echo '# HELP zpool_size_bytes Total size of the ZFS pool in bytes.'
  echo '# TYPE zpool_size_bytes gauge'
  echo '# HELP zpool_alloc_bytes Allocated (used) space in the ZFS pool in bytes.'
  echo '# TYPE zpool_alloc_bytes gauge'
  echo '# HELP zpool_free_bytes Free space in the ZFS pool in bytes.'
  echo '# TYPE zpool_free_bytes gauge'
  echo '# HELP zpool_capacity_ratio Fraction of pool capacity used (0-1), computed from alloc/size.'
  echo '# TYPE zpool_capacity_ratio gauge'
  echo '# HELP zpool_fragmentation_ratio Pool fragmentation as a fraction (0-1).'
  echo '# TYPE zpool_fragmentation_ratio gauge'
  echo '# HELP zpool_health Pool health: 1 if ONLINE, 0 otherwise.'
  echo '# TYPE zpool_health gauge'

  zpool list -Hp | awk '
  {
    name = $1; size = $2; alloc = $3; free = $4; frag = $7; health = $10;
    capratio = (size > 0) ? alloc / size : 0;
    # frag column is an integer percentage (may be "-" if unsupported)
    fragratio = (frag ~ /^[0-9]+$/) ? frag / 100 : 0;
    healthval = (health == "ONLINE") ? 1 : 0;
    printf "zpool_size_bytes{pool=\"%s\"} %d\n", name, size;
    printf "zpool_alloc_bytes{pool=\"%s\"} %d\n", name, alloc;
    printf "zpool_free_bytes{pool=\"%s\"} %d\n", name, free;
    printf "zpool_capacity_ratio{pool=\"%s\"} %.6f\n", name, capratio;
    printf "zpool_fragmentation_ratio{pool=\"%s\"} %.6f\n", name, fragratio;
    printf "zpool_health{pool=\"%s\"} %d\n", name, healthval;
  }'

  # Scrub/resilver scan state, parsed from `zpool status` per pool.
  echo '# HELP zpool_scan_active Active scan on the pool: 0 none, 1 scrub, 2 resilver.'
  echo '# TYPE zpool_scan_active gauge'
  echo '# HELP zpool_scan_percent Percent complete of the active scan (0-100); 0 when idle.'
  echo '# TYPE zpool_scan_percent gauge'
  for pool in $(zpool list -H -o name); do
    st="$(zpool status "$pool" 2>/dev/null || true)"
    active=0
    pct=0
    if printf '%s' "$st" | grep -q 'scrub in progress'; then
      active=1
    elif printf '%s' "$st" | grep -q 'resilver in progress'; then
      active=2
    fi
    if [ "$active" -ne 0 ]; then
      # progress line: "... 15.30% done, 00:45:12 to go" (integer or decimal %)
      pct="$(printf '%s' "$st" | grep -oE '[0-9]+(\.[0-9]+)?% done' | grep -oE '[0-9]+(\.[0-9]+)?' | head -n1 || true)"
      if [ -z "$pct" ]; then pct=0; fi
    fi
    printf 'zpool_scan_active{pool="%s"} %d\n' "$pool" "$active"
    printf 'zpool_scan_percent{pool="%s"} %s\n' "$pool" "$pct"
  done
} > "$TMPFILE"

chmod 0644 "$TMPFILE"
mv -f "$TMPFILE" "$OUTFILE"
trap - EXIT
