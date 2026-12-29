#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Prometheus monitoring stack..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

PROM_DIR="/opt/prometheus"

# ============================================
# 1. CREATE DIRECTORY STRUCTURE
# ============================================
echo "Creating directory structure..."

mkdir -p "${PROM_DIR}"/{rules,data/prometheus,data/alertmanager}

track_change "directory" "${PROM_DIR}"

# ============================================
# 2. DETECT PREVIOUS INSTALLATION
# ============================================
# If prometheus.yml exists (preserved from a REMOVE_DATA=no uninstall),
# the user may have customized scrape targets, alert rules and receivers.
# Never overwrite those configuration files on a reinstall.
if [ -f "${PROM_DIR}/prometheus.yml" ]; then
    REINSTALL="yes"
    echo "Existing Prometheus configuration found, preserving config and data..."
else
    REINSTALL="no"
fi

# ============================================
# 3. CREATE PROMETHEUS CONFIG (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating Prometheus configuration..."

    cat > "${PROM_DIR}/prometheus.yml" << 'EOF'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

alerting:
  alertmanagers:
    - static_configs:
        - targets:
            - alertmanager:9093

rule_files:
  - /etc/prometheus/rules/*.yml

scrape_configs:
  # Prometheus itself
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']

  # Host metrics (CPU, RAM, disk, network)
  - job_name: 'node'
    static_configs:
      - targets: ['node-exporter:9100']

  # Container metrics (per-container CPU, RAM, network, I/O)
  - job_name: 'cadvisor'
    static_configs:
      - targets: ['cadvisor:8080']

  # Endpoint probing with blackbox_exporter.
  # Uncomment and add your own targets (websites, services) below.
  #
  # - job_name: 'blackbox-http'
  #   metrics_path: /probe
  #   params:
  #     module: [http_2xx]
  #   static_configs:
  #     - targets:
  #         - https://example.com
  #         - https://another-site.com
  #   relabel_configs:
  #     - source_labels: [__address__]
  #       target_label: __param_target
  #     - source_labels: [__param_target]
  #       target_label: instance
  #     - target_label: __address__
  #       replacement: blackbox-exporter:9115

  # Additional targets (other servers running node_exporter):
  #
  # - job_name: 'remote-nodes'
  #   static_configs:
  #     - targets:
  #         - '192.168.1.20:9100'
  #         - '192.168.1.21:9100'
EOF

    track_change "file" "${PROM_DIR}/prometheus.yml"
fi

# ============================================
# 4. CREATE ALERTMANAGER CONFIG (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating Alertmanager configuration..."

    cat > "${PROM_DIR}/alertmanager.yml" << 'EOF'
route:
  group_by: ['alertname']
  group_wait: 30s
  group_interval: 5m
  repeat_interval: 4h
  receiver: 'default'

receivers:
  # No notification channel is configured by default.
  # Alerts are received and grouped, but not delivered anywhere.
  # See /root/.prometheus_credentials for how to configure
  # Telegram, email or webhook notifications.
  - name: 'default'
EOF

    track_change "file" "${PROM_DIR}/alertmanager.yml"
fi

# ============================================
# 5. CREATE BLACKBOX CONFIG (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating Blackbox exporter configuration..."

    cat > "${PROM_DIR}/blackbox.yml" << 'EOF'
modules:
  http_2xx:
    prober: http
    timeout: 5s
    http:
      method: GET
      preferred_ip_protocol: "ip4"
      valid_status_codes: []

  http_post_2xx:
    prober: http
    timeout: 5s
    http:
      method: POST
      preferred_ip_protocol: "ip4"

  tcp_connect:
    prober: tcp
    timeout: 5s

  icmp:
    prober: icmp
    timeout: 5s
    icmp:
      preferred_ip_protocol: "ip4"
EOF

    track_change "file" "${PROM_DIR}/blackbox.yml"
fi

# ============================================
# 6. CREATE ALERT RULES (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating alert rules..."

    cat > "${PROM_DIR}/rules/alerts.yml" << 'EOF'
groups:
  - name: host
    rules:
      - alert: TargetDown
        expr: up == 0
        for: 2m
        labels:
          severity: critical
        annotations:
          summary: "Target {{ $labels.instance }} is down"
          description: "{{ $labels.job }} on {{ $labels.instance }} has been unreachable for 2 minutes."

      - alert: HostHighCpuLoad
        expr: 100 - (avg by(instance) (rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100) > 85
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "High CPU load on {{ $labels.instance }}"
          description: "CPU usage is above 85% for more than 5 minutes."

      - alert: HostHighMemoryUsage
        expr: (1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100 > 90
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "High memory usage on {{ $labels.instance }}"
          description: "Memory usage is above 90% for more than 5 minutes."

      - alert: HostLowDiskSpace
        expr: (node_filesystem_avail_bytes{fstype!~"tmpfs|fuse.lxcfs"} / node_filesystem_size_bytes) * 100 < 10
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Low disk space on {{ $labels.instance }}"
          description: "Filesystem {{ $labels.mountpoint }} has less than 10% free space."

  - name: containers
    rules:
      - alert: ContainerHighMemoryUsage
        expr: (container_memory_usage_bytes{name!=""} / (container_spec_memory_limit_bytes{name!=""} > 0)) * 100 > 90
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Container {{ $labels.name }} memory above 90%"
          description: "Container is using more than 90% of its memory limit."

      - alert: ContainerHighCpuUsage
        expr: (rate(container_cpu_usage_seconds_total{name!=""}[5m]) * 100) > 90
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Container {{ $labels.name }} CPU above 90%"
          description: "Container CPU usage has been above 90% for 5 minutes."

      - alert: ContainerRestarting
        expr: rate(container_start_time_seconds{name!=""}[10m]) > 0
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Container {{ $labels.name }} is restarting"
          description: "Container has restarted recently; it may be crash-looping."
EOF

    track_change "file" "${PROM_DIR}/rules/alerts.yml"
fi

# ============================================
# 7. CREATE DOCKER COMPOSE FILE
# ============================================
# The compose file is always regenerated (it defines the component
# versions). Custom scrape targets, alert rules and receivers live in
# the config files, which are preserved on reinstall.
echo "Creating Docker Compose configuration..."

cat > "${PROM_DIR}/docker-compose.yml" << 'EOF'
services:
  prometheus:
    image: prom/prometheus:v3.13.1
    container_name: prometheus
    restart: unless-stopped
    command:
      - '--config.file=/etc/prometheus/prometheus.yml'
      - '--storage.tsdb.path=/prometheus'
      - '--storage.tsdb.retention.time=30d'
      - '--web.enable-lifecycle'
    volumes:
      - ./prometheus.yml:/etc/prometheus/prometheus.yml:ro
      - ./rules:/etc/prometheus/rules:ro
      - ./data/prometheus:/prometheus
    ports:
      - "9090:9090"
    networks:
      - monitoring

  alertmanager:
    image: prom/alertmanager:v0.33.1
    container_name: alertmanager
    restart: unless-stopped
    command:
      - '--config.file=/etc/alertmanager/alertmanager.yml'
      - '--storage.path=/alertmanager'
    volumes:
      - ./alertmanager.yml:/etc/alertmanager/alertmanager.yml:ro
      - ./data/alertmanager:/alertmanager
    ports:
      - "9093:9093"
    networks:
      - monitoring

  node-exporter:
    image: prom/node-exporter:v1.12.0
    container_name: node-exporter
    restart: unless-stopped
    command:
      - '--path.procfs=/host/proc'
      - '--path.sysfs=/host/sys'
      - '--path.rootfs=/rootfs'
      - '--collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)'
    volumes:
      - /proc:/host/proc:ro
      - /sys:/host/sys:ro
      - /:/rootfs:ro
    networks:
      - monitoring

  cadvisor:
    image: ghcr.io/google/cadvisor:v0.60.5
    container_name: cadvisor
    restart: unless-stopped
    privileged: true
    devices:
      - /dev/kmsg
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /var/lib/docker/:/var/lib/docker:ro
      - /dev/disk/:/dev/disk:ro
    networks:
      - monitoring

  blackbox-exporter:
    image: prom/blackbox-exporter:v0.28.0
    container_name: blackbox-exporter
    restart: unless-stopped
    command:
      - '--config.file=/etc/blackbox/blackbox.yml'
    volumes:
      - ./blackbox.yml:/etc/blackbox/blackbox.yml:ro
    networks:
      - monitoring

networks:
  monitoring:
    driver: bridge
EOF

track_change "file" "${PROM_DIR}/docker-compose.yml"

# ============================================
# 8. SET PERMISSIONS
# ============================================
# Prometheus and Alertmanager containers run as user nobody (65534)
echo "Setting permissions for data directories..."

chown -R 65534:65534 "${PROM_DIR}/data"

# ============================================
# 9. START THE STACK
# ============================================
echo "Starting Prometheus stack..."

cd "${PROM_DIR}"
docker compose up -d

track_change "service" "prometheus"
track_change "service" "alertmanager"
track_change "service" "node-exporter"
track_change "service" "cadvisor"
track_change "service" "blackbox-exporter"

# ============================================
# 10. WAIT FOR PROMETHEUS TO BE READY
# ============================================
echo "Waiting for Prometheus to be ready..."

MAX_WAIT=90
ELAPSED=0
INTERVAL=5

while [ $ELAPSED -lt $MAX_WAIT ]; do
    if curl -s -o /dev/null -w "%{http_code}" http://localhost:9090/-/healthy 2>/dev/null | grep -q "200"; then
        echo ""
        echo "Prometheus is ready!"
        break
    fi
    printf "."
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ $ELAPSED -ge $MAX_WAIT ]; then
    echo ""
    echo "WARNING: Prometheus is still starting. Check logs with: docker logs -f prometheus"
fi

# ============================================
# 11. SAVE CREDENTIALS / INFO (fresh install only)
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.prometheus_credentials"

    cat > "${CRED_FILE}" << EOF
Prometheus Monitoring Stack
============================

Web Access (no authentication by default):
------------------------------------------
Prometheus:   http://${SERVER_IP}:9090
Alertmanager: http://${SERVER_IP}:9093

Components installed:
---------------------
prometheus         Metrics collection and time-series database (port 9090)
alertmanager       Alert routing and notification (port 9093)
node-exporter      Host metrics: CPU, RAM, disk, network (internal)
cadvisor           Per-container metrics: CPU, RAM, network, I/O (internal)
blackbox-exporter  Endpoint probing: HTTP, TCP, ICMP (internal)

The exporters are NOT exposed to the network: Prometheus scrapes them
over the internal Docker network. Only Prometheus and Alertmanager
have published ports.

Configuration files:
--------------------
Install directory:  ${PROM_DIR}
Scrape config:      ${PROM_DIR}/prometheus.yml
Alert rules:        ${PROM_DIR}/rules/alerts.yml
Alertmanager:       ${PROM_DIR}/alertmanager.yml
Blackbox probes:    ${PROM_DIR}/blackbox.yml
Metrics database:   ${PROM_DIR}/data/prometheus (30 days retention)

IMPORTANT: docker-compose.yml is regenerated on reinstall. Custom
changes to it (e.g. exposing exporter ports) will be lost. Scrape
targets, alert rules and receivers live in the config files above
and ARE preserved.

Management Commands:
--------------------
View logs:      cd ${PROM_DIR} && docker compose logs -f prometheus
Restart:        cd ${PROM_DIR} && docker compose restart
Stop all:       cd ${PROM_DIR} && docker compose stop
Start all:      cd ${PROM_DIR} && docker compose start
Status:         cd ${PROM_DIR} && docker compose ps
Reload config:  curl -X POST http://localhost:9090/-/reload

Connect to Grafana:
-------------------
In Grafana: Connections > Data sources > Add data source > Prometheus
  URL: http://${SERVER_IP}:9090
Then import a dashboard, for example:
  Node Exporter Full     (dashboard ID 1860)
  Docker/cAdvisor        (dashboard ID 14282)

Adding scrape targets:
----------------------
Edit ${PROM_DIR}/prometheus.yml and add jobs under scrape_configs.
Examples (commented out in the file):
  - Other servers running node_exporter (port 9100)
  - Websites/endpoints to probe via blackbox_exporter

After editing, reload:
  curl -X POST http://localhost:9090/-/reload

Configuring alert notifications (Alertmanager):
-----------------------------------------------
By default alerts are collected but NOT delivered anywhere.
To receive them, edit ${PROM_DIR}/alertmanager.yml.

Example (Telegram):

  receivers:
    - name: 'default'
      telegram_configs:
        - bot_token: 'YOUR_BOT_TOKEN'
          chat_id: YOUR_CHAT_ID
          api_url: 'https://api.telegram.org'

Example (email):

  receivers:
    - name: 'default'
      email_configs:
        - to: 'you@example.com'
          from: 'alerts@example.com'
          smarthost: 'smtp.example.com:587'
          auth_username: 'user'
          auth_password: 'password'

After editing, restart Alertmanager:
  cd ${PROM_DIR} && docker compose restart alertmanager

Security Notes:
---------------
1. Prometheus and Alertmanager have NO authentication.
   Do not expose ports 9090/9093 to the internet.
2. For production, place them behind a reverse proxy with HTTPS
   and authentication (basic auth or SSO).

============================
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 12. FINAL MESSAGE
# ============================================
echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Prometheus stack installed successfully!"
else
    echo "Prometheus stack reinstalled successfully (config and data preserved)!"
fi
echo "============================================"
echo ""
echo "Prometheus:   http://${SERVER_IP}:9090"
echo "Alertmanager: http://${SERVER_IP}:9093"
echo ""
echo "Monitoring this host and all its Docker containers."
echo ""
echo "Next step: add Prometheus as a data source in Grafana"
echo "           (URL: http://${SERVER_IP}:9090)"
echo ""
if [ "$REINSTALL" = "no" ]; then
    echo "Configuration guide saved to: /root/.prometheus_credentials"
fi
echo "============================================"

exit 0
