#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Keycloak..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

KC_DIR="/opt/keycloak"
KC_DATA="/opt/keycloak/db"

# ============================================
# 1. CREATE INSTALLATION DIRECTORY
# ============================================
echo "Creating Keycloak directory structure..."

mkdir -p "${KC_DIR}"
mkdir -p "${KC_DATA}"

track_change "directory" "${KC_DIR}"
track_change "directory" "${KC_DATA}"

# ============================================
# 2. DETECT PREVIOUS INSTALLATION
# ============================================
# If the PostgreSQL data volume already has content (preserved from a
# REMOVE_DATA=no uninstall), the realm, users and admin password are
# already set. Do not regenerate passwords or overwrite the compose
# with new credentials.
if [ -f "${KC_DIR}/.env" ] && [ -d "${KC_DATA}/base" ]; then
    REINSTALL="yes"
    echo "Existing Keycloak data found, preserving configuration and credentials..."

    # Read existing passwords from the preserved .env
    DB_PASSWORD=$(grep -oP '^DB_PASSWORD=\K.*' "${KC_DIR}/.env")
    KC_ADMIN_PASSWORD=$(grep -oP '^KC_ADMIN_PASSWORD=\K.*' "${KC_DIR}/.env")
else
    REINSTALL="no"
    echo "Generating credentials..."

    # Generate random passwords (no /+= to keep values valid everywhere)
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
    KC_ADMIN_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
fi

# ============================================
# 3. GET SERVER IP
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

# ============================================
# 4. CREATE .ENV FILE (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    cat > "${KC_DIR}/.env" << EOF
DB_PASSWORD=${DB_PASSWORD}
KC_ADMIN_USER=admin
KC_ADMIN_PASSWORD=${KC_ADMIN_PASSWORD}
EOF
    chmod 600 "${KC_DIR}/.env"
    track_change "file" "${KC_DIR}/.env"
fi

# ============================================
# 5. CREATE DOCKER COMPOSE FILE
# ============================================
echo "Creating Docker Compose configuration..."

cat > "${KC_DIR}/docker-compose.yml" << 'EOF'
services:
  keycloak-db:
    image: postgres:17
    container_name: keycloak-db
    restart: always
    environment:
      POSTGRES_DB: keycloak
      POSTGRES_USER: keycloak
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - ./db:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U keycloak"]
      interval: 10s
      timeout: 5s
      retries: 5
    networks:
      - keycloak

  keycloak:
    image: quay.io/keycloak/keycloak:26.7.0
    container_name: keycloak
    restart: always
    command: start
    depends_on:
      keycloak-db:
        condition: service_healthy
    environment:
      KC_DB: postgres
      KC_DB_URL: jdbc:postgresql://keycloak-db:5432/keycloak
      KC_DB_USERNAME: keycloak
      KC_DB_PASSWORD: ${DB_PASSWORD}
      KC_BOOTSTRAP_ADMIN_USERNAME: ${KC_ADMIN_USER}
      KC_BOOTSTRAP_ADMIN_PASSWORD: ${KC_ADMIN_PASSWORD}
      KC_HTTP_ENABLED: "true"
      KC_HOSTNAME_STRICT: "false"
      KC_HEALTH_ENABLED: "true"
    ports:
      - "8080:8080"
    networks:
      - keycloak

networks:
  keycloak:
    driver: bridge
EOF

track_change "file" "${KC_DIR}/docker-compose.yml"

# ============================================
# 6. START KEYCLOAK
# ============================================
echo "Starting Keycloak..."

cd "${KC_DIR}"
docker compose up -d

track_change "service" "keycloak"
track_change "service" "keycloak-db"

# ============================================
# 7. WAIT FOR KEYCLOAK TO BE READY
# ============================================
echo "Waiting for Keycloak to be ready (this can take a minute)..."

MAX_WAIT=180
ELAPSED=0
INTERVAL=10

while [ $ELAPSED -lt $MAX_WAIT ]; do
    if curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/ 2>/dev/null | grep -q "200\|302\|303"; then
        echo ""
        echo "Keycloak is ready!"
        break
    fi
    printf "."
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ $ELAPSED -ge $MAX_WAIT ]; then
    echo ""
    echo "WARNING: Keycloak is still starting. Check logs with: docker logs -f keycloak"
fi

# ============================================
# 8. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.keycloak_credentials"

    cat > "${CRED_FILE}" << EOF
Keycloak Installation
======================

Admin Console Access:
---------------------
URL: http://localhost:8080
URL: http://${SERVER_IP}:8080

Admin Credentials:
------------------
Username: admin
Password: ${KC_ADMIN_PASSWORD}

Security Hardening (recommended first step):
--------------------------------------------
The admin account above is a temporary bootstrap admin.
For production, create a permanent admin and remove the temporary one:
  1. Log in to the Admin Console.
  2. Go to the 'master' realm > Users > Add user.
  3. Create your admin user, set a password (Credentials tab), and
     assign the 'admin' role (Role mapping tab).
  4. Log in with the new admin and delete the temporary 'admin' user.

Database Information:
---------------------
Database: keycloak (PostgreSQL, containerized)
DB User: keycloak
DB Password: ${DB_PASSWORD}

Configuration:
--------------
Install directory: ${KC_DIR}
Compose file: ${KC_DIR}/docker-compose.yml
Environment file: ${KC_DIR}/.env
Database volume: ${KC_DATA}

Management Commands:
--------------------
View logs:     cd ${KC_DIR} && docker compose logs -f keycloak
Restart:       cd ${KC_DIR} && docker compose restart keycloak
Stop all:      cd ${KC_DIR} && docker compose stop
Start all:     cd ${KC_DIR} && docker compose start
Status:        cd ${KC_DIR} && docker compose ps

Connecting an application (SSO) — quick outline:
------------------------------------------------
1. Log in to the Admin Console.
2. Create a new Realm (or use 'master' for testing).
3. Create a Client (OpenID Connect) for your app (e.g. GLPI).
4. Set the client's Redirect URI to your app's callback URL.
5. In your app, configure OIDC pointing to:
   http://${SERVER_IP}:8080/realms/<realm>/.well-known/openid-configuration
6. (Optional) Federate users from FreeIPA:
   User Federation > Add provider > LDAP, pointing to your FreeIPA server.

Production Setup (IMPORTANT — final step for production):
----------------------------------------------------------
This installation runs over HTTP for initial access and configuration.
For production, you MUST enable HTTPS with a real hostname:

1. Edit ${KC_DIR}/docker-compose.yml and set on the keycloak service:
     KC_HOSTNAME: https://auth.yourdomain.com
     KC_HOSTNAME_STRICT: "true"
     KC_PROXY_HEADERS: xforwarded
   (keep KC_HTTP_ENABLED "true" if terminating TLS at a reverse proxy)

2. Place Keycloak behind Nginx/Traefik/Caddy with a valid TLS certificate.

3. Recreate the container (data is preserved in the volume):
     cd ${KC_DIR} && docker compose up -d

4. Update the Redirect URIs of your existing clients to the new HTTPS URL.

Never expose Keycloak over plain HTTP to the internet in production.

======================================
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 9. FINAL MESSAGE
# ============================================
echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Keycloak installed successfully!"
else
    echo "Keycloak reinstalled successfully (data preserved)!"
fi
echo "============================================"
echo ""
echo "Admin Console:"
echo "  http://localhost:8080"
echo "  http://${SERVER_IP}:8080"
echo ""
echo "Admin user: admin"
if [ "$REINSTALL" = "no" ]; then
    echo "Admin password: see /root/.keycloak_credentials"
fi
echo ""
echo "NOTE: For production, enable HTTPS with a real hostname."
echo "      See /root/.keycloak_credentials for the steps."
echo "============================================"

exit 0
