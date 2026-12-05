{ config, pkgs, tailscaleHost, ... }:

let
  blackboxConfig = pkgs.writeText "blackbox.yml" ''
    modules:
      http_2xx:
        prober: http
        timeout: 5s
        http:
          valid_http_versions: ["HTTP/1.1", "HTTP/2.0"]
          valid_status_codes: []
          method: GET
  '';

  alertRules = pkgs.writeText "rules.yml" ''
    groups:
      - name: service_availability
        rules:
          - alert: ServiceDown
            expr: probe_success == 0
            for: 2m
            labels:
              severity: critical
            annotations:
              summary: "Service Down: {{ $labels.service }}"
              description: "The {{ $labels.service }} service ({{ $labels.instance }}) has been unreachable for more than 2 minutes."

      - name: node_resources
        rules:
          - alert: HighCPUUsage
            expr: 100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100) > 85
            for: 5m
            labels:
              severity: warning
            annotations:
              summary: "High CPU usage"
              description: "CPU usage has been above 85% for more than 5 minutes (current: {{ $value | printf \"%.1f\" }}%)."

          - alert: HighMemoryUsage
            expr: (1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100 > 85
            for: 5m
            labels:
              severity: warning
            annotations:
              summary: "High memory usage"
              description: "Memory usage has been above 85% for more than 5 minutes (current: {{ $value | printf \"%.1f\" }}%)."

          - alert: LowDiskSpace
            expr: (1 - (node_filesystem_avail_bytes{fstype!~"tmpfs|devtmpfs|efivarfs"} / node_filesystem_size_bytes{fstype!~"tmpfs|devtmpfs|efivarfs"})) * 100 > 85
            for: 5m
            labels:
              severity: warning
            annotations:
              summary: "Low disk space on {{ $labels.mountpoint }}"
              description: "Disk usage on {{ $labels.mountpoint }} has been above 85% for more than 5 minutes (current: {{ $value | printf \"%.1f\" }}%)."

          - alert: CriticalDiskSpace
            expr: (1 - (node_filesystem_avail_bytes{fstype!~"tmpfs|devtmpfs|efivarfs"} / node_filesystem_size_bytes{fstype!~"tmpfs|devtmpfs|efivarfs"})) * 100 > 95
            for: 5m
            labels:
              severity: critical
            annotations:
              summary: "Critical disk space on {{ $labels.mountpoint }}"
              description: "Disk usage on {{ $labels.mountpoint }} has been above 95% for more than 5 minutes (current: {{ $value | printf \"%.1f\" }}%). Immediate action required."

      - name: system_events
        rules:
          - alert: ServerRebooted
            expr: (time() - node_boot_time_seconds) < 300
            labels:
              severity: critical
            annotations:
              summary: "Server rebooted"
              description: "node_boot_time_seconds shows a boot within the last 5 minutes. allowReboot is false, so this wasn't an unattended NixOS upgrade — likely the hardware watchdog, a kernel.panic auto-reboot, or a manual restart. Check `journalctl -b -1 -p err` for the prior boot's tail."

      - name: backups
        rules:
          - alert: ResticBackupFailed
            expr: node_systemd_unit_state{name="restic-backups-hetzner.service",state="failed"} == 1
            for: 5m
            labels:
              severity: critical
            annotations:
              summary: "Restic backup failed"
              description: "The restic backup service has entered a failed state."

          - alert: ResticBackupStale
            expr: time() - node_systemd_timer_last_trigger_seconds{name="restic-backups-hetzner.timer"} > 90000
            for: 1h
            labels:
              severity: warning
            annotations:
              summary: "Restic backup hasn't run in over 25 hours"
              description: "The last restic backup ran more than 25 hours ago."

          - alert: PaperlessExportFailed
            expr: node_systemd_unit_state{name="paperless-export.service",state="failed"} == 1
            for: 5m
            labels:
              severity: critical
            annotations:
              summary: "Paperless export failed"
              description: "The nightly Paperless export failed, so tonight's restic backup holds a stale export. Check `journalctl -u paperless-export`."

          - alert: PaperlessImportFailed
            expr: node_systemd_unit_state{name="paperless-import.service",state="failed"} == 1
            for: 5m
            labels:
              severity: warning
            annotations:
              summary: "Paperless import failed"
              description: "Last night's import of new Dropbox documents into Paperless failed. Check `journalctl -u paperless-import`. Files that failed are skipped on the next run."

          - alert: SyncthingDown
            expr: node_systemd_unit_state{name="syncthing.service",state="active"} == 0
            for: 15m
            labels:
              severity: warning
            annotations:
              summary: "Syncthing is not running"
              description: "The Dropbox mirror on :8090 is not receiving changes from the laptop. Check `journalctl -u syncthing`."
  '';

  prometheusConfig = pkgs.writeText "prometheus.yml" ''
    global:
      scrape_interval: 15s
      evaluation_interval: 15s

    alerting:
      alertmanagers:
        - static_configs:
            - targets: ['127.0.0.1:19093']

    rule_files:
      - /etc/prometheus/rules.yml

    scrape_configs:
      - job_name: 'prometheus'
        static_configs:
          - targets: ['127.0.0.1:19090']

      - job_name: 'alertmanager'
        static_configs:
          - targets: ['127.0.0.1:19093']

      - job_name: 'node'
        static_configs:
          - targets: ['127.0.0.1:9100']

      - job_name: 'blackbox'
        metrics_path: /probe
        params:
          module: [http_2xx]
        static_configs:
          - targets: ["https://${tailscaleHost}:5006"]
            labels:
              service: "Actual Budget"
          - targets: ["https://${tailscaleHost}:8443"]
            labels:
              service: "Kanidm"
          - targets: ["https://${tailscaleHost}:9090"]
            labels:
              service: "Prometheus"
          - targets: ["https://${tailscaleHost}:9093"]
            labels:
              service: "Alertmanager"
          - targets: ["https://${tailscaleHost}:3000"]
            labels:
              service: "Grafana"
          - targets: ["https://${tailscaleHost}:8080"]
            labels:
              service: "Miniflux"
          - targets: ["https://${tailscaleHost}:8000"]
            labels:
              service: "Paperless"
          # The files themselves need a login, so probe oauth2-proxy's ping
          # through Caddy instead: proves TLS, Caddy and oauth2-proxy are up.
          - targets: ["https://${tailscaleHost}:8090/oauth2/ping"]
            labels:
              service: "Dropbox Files"
          - targets: ["https://${tailscaleHost}:3002"]
            labels:
              service: "SilverBullet"
          # Returns 400 until Home Assistant trusts Caddy as a proxy (setup
          # step 2 in home-assistant.nix), so this alerts right after the
          # first deploy.
          - targets: ["https://${tailscaleHost}:8123"]
            labels:
              service: "Home Assistant"
        relabel_configs:
          - source_labels: [__address__]
            target_label: __param_target
          - source_labels: [__param_target]
            target_label: instance
          - target_label: __address__
            replacement: '127.0.0.1:19115'
  '';
in

{
  virtualisation.oci-containers.containers.blackbox-exporter = {
    image = "prom/blackbox-exporter:v0.29.1";
    extraOptions = [ "--network=host" ];
    # Podman strips the host nameserver (100.100.100.100, Tailscale MagicDNS) when
    # generating the container's /etc/resolv.conf, leaving it without a nameserver.
    # blackbox-exporter (Go) then falls back to [::1]:53 and every probe fails with
    # "connection refused" — all targets are MagicDNS names. Same fix as miniflux:
    # bind-mount the host's working resolv.conf instead.
    volumes = [
      "${blackboxConfig}:/etc/blackbox/blackbox.yml:ro"
      "/etc/resolv.conf:/etc/resolv.conf:ro"
    ];
    cmd = [
      "--config.file=/etc/blackbox/blackbox.yml"
      "--web.listen-address=127.0.0.1:19115"
    ];
    autoStart = true;
  };

  virtualisation.oci-containers.containers.prometheus = {
    image = "prom/prometheus:v3.16.0";
    extraOptions = [ "--network=host" ];
    volumes = [
      "${prometheusConfig}:/etc/prometheus/prometheus.yml:ro"
      "${alertRules}:/etc/prometheus/rules.yml:ro"
      "/var/lib/prometheus:/prometheus"
    ];
    cmd = [
      "--config.file=/etc/prometheus/prometheus.yml"
      "--storage.tsdb.path=/prometheus"
      "--web.listen-address=127.0.0.1:19090"
      # Storage is intentionally kept small — 7 days and 2 GB max by design.
      "--storage.tsdb.retention.time=7d"
      "--storage.tsdb.retention.size=2GB"
    ];
    autoStart = true;
  };

  systemd.tmpfiles.rules = [
    # prom/prometheus and prom/blackbox-exporter images run as nobody — directories must be owned by that user.
    "d /var/lib/prometheus 0750 nobody nobody -"
  ];

  services.prometheus.exporters.node = {
    enable = true;
    listenAddress = "127.0.0.1";
    port = 9100;
    enabledCollectors = [ "systemd" ];
  };

  networking.firewall.allowedTCPPorts = [ 9090 ];
}
