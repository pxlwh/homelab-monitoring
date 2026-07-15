# homelab-monitoring

Prometheus + Grafana observability for a Proxmox / ZFS homelab, focused on the
metrics the stock exporters **don't** give you.

`node_exporter` reports CPU, memory, disk I/O, and ZFS ARC stats — but it has no
idea whether a ZFS pool is degraded, how full it is, whether a scrub is running,
or that Proxmox exists at all. Those are exactly the things you want to alert on.
This repo closes that gap with two small, dependency-free
[textfile-collector](https://github.com/prometheus/node_exporter#textfile-collector)
scripts and a Grafana dashboard to visualize the result.

## What it exposes

| Metric | Source | Why it matters |
|---|---|---|
| `zpool_health{pool}` | `collectors/zpool-textfile.sh` | `1` = ONLINE, `0` = degraded/faulted — alert target |
| `zpool_capacity_ratio{pool}` | ″ | pool fullness (0–1); ZFS performance falls off a cliff when near-full |
| `zpool_fragmentation_ratio{pool}` | ″ | fragmentation trend |
| `zpool_size_bytes` / `zpool_alloc_bytes` / `zpool_free_bytes` | ″ | capacity planning |
| `zpool_scan_active{pool}` | ″ | `0` idle / `1` scrub / `2` resilver in progress |
| `zpool_scan_percent{pool}` | ″ | live scrub/resilver progress (0–100) |
| `pve_ct_running` / `pve_ct_total` | `collectors/ct-metrics.sh` | Proxmox LXC inventory; alert if `running < total` |
| `zfs_snapshots_total` | ″ | snapshot count — catch runaway retention |

Each collector writes atomically (`tmp` + `mv`) so `node_exporter` never reads a
half-written file, and both run on a systemd timer.

## Layout

```
collectors/   zpool-textfile.sh, ct-metrics.sh   → write .prom files
systemd/      *.service + *.timer                → schedule the collectors
grafana/      hardware-dashboard.json            → import into Grafana
prometheus/   scrape-config.example.yml          → sample node scrape
```

## Install

On the Proxmox / ZFS host:

```sh
# 1. drop the collectors in place
sudo install -m 0755 collectors/zpool-textfile.sh collectors/ct-metrics.sh /usr/local/bin/

# 2. make sure node_exporter has the textfile collector enabled, pointing at
#    /var/lib/prometheus/node-exporter (the path the collectors write to)
#    e.g. --collector.textfile.directory=/var/lib/prometheus/node-exporter

# 3. schedule them
sudo cp systemd/*.service systemd/*.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now zpool-textfile.timer ct-metrics.timer
```

Then point Prometheus at the node (see `prometheus/scrape-config.example.yml`)
and import `grafana/hardware-dashboard.json`. The dashboard has a `$node`
template variable, so it works for any host once Prometheus is scraping it.

## The dashboard

Single-pane hardware view: IPMI inlet/CPU/exhaust temps and total power draw, fan
speeds, per-disk SMART health and NVMe wear, ZFS pool capacity and used bytes,
and a live scrub/resilver progress panel driven by the `zpool_scan_*` metrics
above.

> The thermal and SMART panels additionally use the community
> [`ipmi_exporter`](https://github.com/prometheus-community/ipmi_exporter) and
> [`smartctl_exporter`](https://github.com/prometheus-community/smartctl_exporter).
> The ZFS and Proxmox panels are driven entirely by the collectors in this repo.

## Requirements

- Prometheus + Grafana
- `node_exporter` with the textfile collector enabled
- ZFS (`zpool` / `zfs` CLI) and, for `ct-metrics.sh`, Proxmox VE (`pct`)
- optional: `ipmi_exporter`, `smartctl_exporter` for the hardware panels

## License

MIT — see [LICENSE](LICENSE).
