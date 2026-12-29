#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing FreeIPA Server..."

# Track changes function
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. CREATE INSTALLATION DIRECTORIES
# ============================================
echo "Creating installation directories..."

FREEIPA_DIR="/opt/freeipa"
FREEIPA_DATA="/opt/freeipa-data"

mkdir -p "${FREEIPA_DIR}"
track_change "directory" "${FREEIPA_DIR}"

mkdir -p "${FREEIPA_DATA}"
track_change "directory" "${FREEIPA_DATA}"

# ============================================
# 2. DETECT PREVIOUS INSTALLATION
# ============================================
# If FreeIPA data already exists (from a REMOVE_DATA=no uninstall or a
# reinstall), the realm is already configured with its original admin
# password. Do not regenerate the password or overwrite credentials.
if [ -f "${FREEIPA_DATA}/etc/ipa/default.conf" ]; then
    REINSTALL="yes"
    echo "Existing FreeIPA data found, preserving realm and credentials..."
else
    REINSTALL="no"
fi

# ============================================
# 3. DETECT SERVER IP
# ============================================
echo "Detecting server IP..."

SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    echo "ERROR: Could not detect server IP address"
    exit 1
fi

echo "Server IP detected: ${SERVER_IP}"

# ============================================
# 4. DETECT DEFAULT GATEWAY (DNS FORWARDER)
# ============================================
echo "Detecting default gateway for DNS forwarding..."

GATEWAY_IP=$(ip route | awk '/default/ {print $3; exit}')

if [ -z "$GATEWAY_IP" ]; then
    GATEWAY_IP="8.8.8.8"
    echo "WARNING: Could not detect gateway, using ${GATEWAY_IP} as DNS forwarder"
else
    echo "Gateway detected: ${GATEWAY_IP}"
fi

# ============================================
# 5. GENERATE ADMIN PASSWORD (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Generating admin password..."
    FREEIPA_ADMIN_PASS=$(openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | head -c 24)
fi

# ============================================
# 6. CREATE DOCKER COMPOSE FILE
# ============================================
echo "Creating Docker Compose configuration..."

if [ "$REINSTALL" = "no" ]; then
    # Fresh install: full compose with server install command
    cat > "${FREEIPA_DIR}/docker-compose.yml" << EOF
services:
  freeipa:
    image: freeipa/freeipa-server:almalinux-10
    container_name: freeipa
    hostname: freeipa.synex.test
    restart: unless-stopped
    cgroup: host
    ports:
      - "53:53/udp"
      - "53:53/tcp"
      - "80:80/tcp"
      - "443:443/tcp"
      - "389:389/tcp"
      - "636:636/tcp"
      - "88:88/tcp"
      - "88:88/udp"
      - "464:464/tcp"
      - "464:464/udp"
      - "123:123/udp"
    volumes:
      - ${FREEIPA_DATA}:/data
      - /sys/fs/cgroup:/sys/fs/cgroup
    tmpfs:
      - /run
      - /tmp
    dns:
      - 127.0.0.1
    extra_hosts:
      - "freeipa.synex.test:${SERVER_IP}"
    environment:
      TZ: "America/Argentina/Buenos_Aires"
      PASSWORD: "${FREEIPA_ADMIN_PASS}"
      IPA_SERVER_IP: "${SERVER_IP}"
    command:
      - ipa-server-install
      - -U
      - --realm=SYNEX.TEST
      - --domain=synex.test
      - --setup-dns
      - --auto-forwarders
      - --no-ntp
      - --ip-address=${SERVER_IP}
      - --skip-mem-check
EOF
else
    # Reinstall: compose without install command (data already configured);
    # the container just starts the existing configured server.
    cat > "${FREEIPA_DIR}/docker-compose.yml" << EOF
services:
  freeipa:
    image: freeipa/freeipa-server:almalinux-10
    container_name: freeipa
    hostname: freeipa.synex.test
    restart: unless-stopped
    cgroup: host
    ports:
      - "53:53/udp"
      - "53:53/tcp"
      - "80:80/tcp"
      - "443:443/tcp"
      - "389:389/tcp"
      - "636:636/tcp"
      - "88:88/tcp"
      - "88:88/udp"
      - "464:464/tcp"
      - "464:464/udp"
      - "123:123/udp"
    volumes:
      - ${FREEIPA_DATA}:/data
      - /sys/fs/cgroup:/sys/fs/cgroup
    tmpfs:
      - /run
      - /tmp
    dns:
      - 127.0.0.1
    extra_hosts:
      - "freeipa.synex.test:${SERVER_IP}"
    environment:
      TZ: "America/Argentina/Buenos_Aires"
      IPA_SERVER_IP: "${SERVER_IP}"
EOF
fi

track_change "file" "${FREEIPA_DIR}/docker-compose.yml"

# ============================================
# 7. START FREEIPA
# ============================================
echo "Starting FreeIPA Server..."
echo "NOTE: Initial setup takes several minutes. Please be patient."

cd "${FREEIPA_DIR}"
docker compose up -d

track_change "service" "freeipa"

# ============================================
# 8. WAIT FOR INSTALLATION TO COMPLETE
# ============================================
echo "Waiting for FreeIPA to be ready..."
echo "This process can take several minutes."
echo ""

MAX_WAIT=900
ELAPSED=0
INTERVAL=15

while [ $ELAPSED -lt $MAX_WAIT ]; do
    if ! docker ps --format '{{.Names}}' | grep -q "^freeipa$"; then
        echo ""
        echo "ERROR: FreeIPA container stopped unexpectedly"
        echo "Check logs with: docker logs freeipa"
        exit 1
    fi

    if docker logs freeipa 2>&1 | grep -q "FreeIPA server configured\|FreeIPA server started"; then
        echo ""
        echo "FreeIPA is ready!"
        break
    fi

    printf "."
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ $ELAPSED -ge $MAX_WAIT ]; then
    echo ""
    echo "WARNING: FreeIPA is still starting after ${MAX_WAIT} seconds"
    echo "Check logs with: docker logs -f freeipa"
fi

# ============================================
# 9. VERIFY SERVICES
# ============================================
echo "Verifying FreeIPA services..."

sleep 10

if docker exec freeipa ipactl status > /dev/null 2>&1; then
    echo "FreeIPA services are running correctly"
    docker exec freeipa ipactl status
else
    echo "WARNING: Could not verify FreeIPA services status"
    echo "The server may still be starting. Check with: docker exec -it freeipa ipactl status"
fi

# ============================================
# 10. CONFIGURE DNS FORWARDER (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Configuring DNS forwarder..."

    if docker exec freeipa bash -c "echo '${FREEIPA_ADMIN_PASS}' | kinit admin 2>/dev/null"; then
        docker exec freeipa ipa dnsconfig-mod --forwarder="${GATEWAY_IP}" > /dev/null 2>&1 && \
            echo "DNS forwarder configured: ${GATEWAY_IP}" || \
            echo "WARNING: Could not configure DNS forwarder. Configure manually from FreeIPA Web UI."
    else
        echo "WARNING: Could not authenticate to configure DNS forwarder"
        echo "Configure manually after installation with:"
        echo "  docker exec -it freeipa bash"
        echo "  kinit admin"
        echo "  ipa dnsconfig-mod --forwarder=${GATEWAY_IP}"
    fi
fi

# ============================================
# 11. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.freeipa_credentials"

    cat > "${CRED_FILE}" << EOF
FreeIPA Server Installation
============================

Web UI Access:
--------------
URL: https://${SERVER_IP}
URL: https://freeipa.synex.test (requires DNS or /etc/hosts entry)

Admin Credentials:
------------------
Username: admin
Password: ${FREEIPA_ADMIN_PASS}

Domain Information:
-------------------
Domain: synex.test
Realm: SYNEX.TEST
FQDN: freeipa.synex.test

Service Ports:
--------------
DNS:      53  (TCP/UDP)
HTTP:     80  (TCP)
HTTPS:    443 (TCP)
LDAP:     389 (TCP)
LDAPS:    636 (TCP)
Kerberos: 88  (TCP/UDP)
Kpasswd:  464 (TCP/UDP)
NTP:      123 (UDP)

Useful Commands:
----------------
# Check server status
docker exec -it freeipa ipactl status

# View logs
docker logs -f freeipa

# Access FreeIPA shell
docker exec -it freeipa bash

# Get Kerberos ticket
docker exec -it freeipa bash -c "kinit admin"

# Create a new user
docker exec -it freeipa bash -c "kinit admin && ipa user-add USERNAME --first=FIRST --last=LAST --password"

# List users
docker exec -it freeipa bash -c "kinit admin && ipa user-find"

DNS Forwarder:
--------------
Configured: ${GATEWAY_IP}

Client Join (from Synex Desktop or any Debian-based client):
------------------------------------------------------------
1. Install client packages:
   sudo apt install -y freeipa-client sssd sssd-tools libnss-sss libpam-sss oddjob oddjob-mkhomedir

2. Add FreeIPA server to hosts:
   echo "${SERVER_IP} freeipa.synex.test freeipa" | sudo tee -a /etc/hosts

3. Set client hostname:
   sudo hostnamectl set-hostname clientname.synex.test
   echo "CLIENT_IP clientname.synex.test clientname" | sudo tee -a /etc/hosts

4. Join the domain:
   sudo ipa-client-install --domain=synex.test --server=freeipa.synex.test --realm=SYNEX.TEST --mkhomedir

NOTE: The domain synex.test is a default for initial deployment.
You can configure your own domain from the FreeIPA Web UI.

Installation Directory: ${FREEIPA_DIR}
Data Directory: ${FREEIPA_DATA}
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

echo ""
echo "=========================================="
if [ "$REINSTALL" = "no" ]; then
    echo " FreeIPA Server installed successfully!"
    echo ""
    echo " Web UI: https://${SERVER_IP}"
    echo " Admin user: admin"
    echo " Password: see ${CRED_FILE}"
    echo " Credentials saved to: ${CRED_FILE}"
else
    echo " FreeIPA Server reinstalled successfully!"
    echo ""
    echo " Web UI: https://${SERVER_IP}"
    echo " Existing realm and credentials preserved."
    echo " Original credentials: ${FREEIPA_DATA} (and /root/.freeipa_credentials if kept)"
fi
echo "=========================================="

exit 0
