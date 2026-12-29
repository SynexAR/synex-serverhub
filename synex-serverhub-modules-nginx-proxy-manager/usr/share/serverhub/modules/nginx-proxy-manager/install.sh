#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Nginx Proxy Manager..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. CREATE INSTALLATION DIRECTORY
# ============================================
echo "Creating installation directory..."

NPM_DIR="/opt/nginx-proxy-manager"
mkdir -p "${NPM_DIR}"
track_change "directory" "${NPM_DIR}"

# ============================================
# 2. CREATE DOCKER COMPOSE FILE
# ============================================
echo "Creating Docker Compose configuration..."

cat > "${NPM_DIR}/docker-compose.yml" << 'EOF'
services:
  app:
    image: 'jc21/nginx-proxy-manager:latest'
    container_name: nginx-proxy-manager
    restart: unless-stopped
    ports:
      - '80:80'      # Public HTTP Port
      - '443:443'    # Public HTTPS Port
      - '81:81'      # Admin Web Port
    volumes:
      - ./data:/data
      - ./letsencrypt:/etc/letsencrypt
    environment:
      # Uncomment if IPv6 is not enabled on your host
      # DISABLE_IPV6: 'true'

      # SQLite database (default)
      DB_SQLITE_FILE: "/data/database.sqlite"

    # Health check
    healthcheck:
      test: ["CMD", "/bin/check-health"]
      interval: 10s
      timeout: 3s
EOF

track_change "file" "${NPM_DIR}/docker-compose.yml"

# ============================================
# 3. START NGINX PROXY MANAGER
# ============================================
echo "Starting Nginx Proxy Manager..."

cd "${NPM_DIR}"
docker compose up -d

# Wait for container to be healthy
echo "Waiting for Nginx Proxy Manager to start..."
sleep 10

# Check if container is running
if ! docker ps | grep -q nginx-proxy-manager; then
    echo "ERROR: Nginx Proxy Manager container failed to start"
    docker compose logs
    exit 1
fi

track_change "service" "nginx-proxy-manager"

# ============================================
# 4. GET SERVER IP
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

# ============================================
# 5. SAVE CREDENTIALS
# ============================================
CRED_FILE="/root/.nginx-proxy-manager_credentials"

cat > "${CRED_FILE}" << EOF
Nginx Proxy Manager Installation
==================================

Admin Panel Access:
-------------------
URL: http://localhost:81
URL: http://${SERVER_IP}:81

Default Credentials (CHANGE IMMEDIATELY):
------------------------------------------
Email: admin@example.com
Password: changeme

IMPORTANT: Change these credentials after first login!

First Login Steps:
------------------
1. Access the admin panel at http://${SERVER_IP}:81
2. Login with the default credentials above
3. You will be prompted to change the email and password
4. Set a strong new password

Configuration:
--------------
Docker Compose file: ${NPM_DIR}/docker-compose.yml
Data directory: ${NPM_DIR}/data
SSL certificates: ${NPM_DIR}/letsencrypt

Management Commands:
--------------------
View logs:    cd ${NPM_DIR} && docker compose logs -f
Restart:      cd ${NPM_DIR} && docker compose restart
Stop:         cd ${NPM_DIR} && docker compose stop
Start:        cd ${NPM_DIR} && docker compose start

Adding Proxy Hosts:
-------------------
1. Login to admin panel
2. Go to "Proxy Hosts"
3. Click "Add Proxy Host"
4. Fill in:
   - Domain: your-domain.com
   - Forward Hostname/IP: localhost (or container name)
   - Forward Port: application port (e.g., 8080)
5. Enable SSL tab and request Let's Encrypt certificate

Example Proxy Configuration:
----------------------------
Domain: glpi.empresa.com
Forward to: localhost:8080
SSL: ✓ Request Let's Encrypt certificate

==================================
EOF

chmod 600 "${CRED_FILE}"
track_change "file" "${CRED_FILE}"

# ============================================
# 6. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

# Check if port 81 is accessible
if curl -s -o /dev/null -w "%{http_code}" http://localhost:81 | grep -q "200\|302"; then
    echo "✓ Nginx Proxy Manager is responding on port 81"
else
    echo "⚠ Warning: NPM may not be fully ready yet (this is normal)"
fi

# ============================================
# 7. FINAL MESSAGE
# ============================================
echo ""
echo "============================================"
echo "Nginx Proxy Manager installed successfully!"
echo "============================================"
echo ""
echo "Access admin panel:"
echo "  http://localhost:81"
echo "  http://${SERVER_IP}:81"
echo ""
echo "Default credentials:"
echo "  Email: admin@example.com"
echo "  Password: changeme"
echo ""
echo "⚠️  IMPORTANT: Change credentials on first login!"
echo ""
echo "Credentials saved to: ${CRED_FILE}"
echo "============================================"

exit 0
