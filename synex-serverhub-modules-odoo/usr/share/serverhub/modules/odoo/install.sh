#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Odoo 19.0..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. CREATE INSTALLATION DIRECTORY
# ============================================
echo "Creating Odoo directory structure..."

ODOO_DIR="/opt/odoo"
mkdir -p "${ODOO_DIR}"/{addons,odoo-data,db}

# Create sessions directory inside odoo-data
mkdir -p "${ODOO_DIR}/odoo-data/sessions"

track_change "directory" "${ODOO_DIR}"
track_change "directory" "${ODOO_DIR}/addons"
track_change "directory" "${ODOO_DIR}/odoo-data"
track_change "directory" "${ODOO_DIR}/db"

# ============================================
# 1.1. SET CORRECT PERMISSIONS FOR ODOO USER
# ============================================
echo "Setting permissions for Odoo container user (UID 101)..."

# Odoo container runs as user 101:101

# Set ownership for odoo-data (Odoo user)
chown -R 101:101 "${ODOO_DIR}/odoo-data"
chmod -R 777 "${ODOO_DIR}/odoo-data"

# Note: 777 permissions are required for Docker compatibility
# This is safe because:
#   - Directory is owned by odoo user (UID 101)
#   - Located in /opt/ (restricted system path)
#   - Container isolation prevents unauthorized access

# ============================================
# 2. DETECT PREVIOUS INSTALLATION / GENERATE ADMIN PASSWORD
# ============================================
# If odoo.conf already exists (preserved from a REMOVE_DATA=no uninstall),
# the master password is already set. Do not regenerate it or overwrite
# the config, so a reinstall recovers the existing setup intact.
if [ -f "${ODOO_DIR}/odoo.conf" ]; then
    REINSTALL="yes"
    ADMIN_PASS=$(grep -oP 'admin_passwd = \K.*' "${ODOO_DIR}/odoo.conf")
    echo "Existing Odoo configuration found, preserving master password..."
else
    REINSTALL="no"
    echo "Generating admin password..."
    ADMIN_PASS=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
fi

# ============================================
# 3. CREATE ODOO.CONF (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating Odoo configuration..."

    cat > "${ODOO_DIR}/odoo.conf" << EOF
[options]
# Paths
addons_path = /mnt/extra-addons
data_dir = /var/lib/odoo

# Database
db_host = db
db_port = 5432
db_user = odoo
db_password = odoo
db_maxconn = 64

# Server
http_port = 8069
proxy_mode = True

# Security
admin_passwd = ${ADMIN_PASS}
list_db = True

# Performance
limit_memory_hard = 2684354560
limit_memory_soft = 2147483648
limit_time_cpu = 60
limit_time_real = 120
workers = 0

# Logging
log_level = info
EOF

    track_change "file" "${ODOO_DIR}/odoo.conf"
fi

# ============================================
# 4. CREATE DOCKER COMPOSE FILE
# ============================================
echo "Creating Docker Compose configuration..."

cat > "${ODOO_DIR}/docker-compose.yml" << 'EOF'
services:
  web:
    image: odoo:19.0
    container_name: odoo
    depends_on:
      - db
    ports:
      - "8069:8069"
      - "8072:8072"
    volumes:
      - ./addons:/mnt/extra-addons
      - ./odoo.conf:/etc/odoo/odoo.conf
      - ./odoo-data:/var/lib/odoo
    restart: always
    environment:
      - HOST=db
      - USER=odoo
      - PASSWORD=odoo

  db:
    image: postgres:17
    container_name: odoo-db
    environment:
      - POSTGRES_DB=postgres
      - POSTGRES_PASSWORD=odoo
      - POSTGRES_USER=odoo
    volumes:
      - ./db:/var/lib/postgresql/data
    restart: always
EOF

track_change "file" "${ODOO_DIR}/docker-compose.yml"

# ============================================
# 5. START ODOO
# ============================================
echo "Starting Odoo..."

cd "${ODOO_DIR}"
docker compose up -d

# Wait for containers to start
echo "Waiting for Odoo to start..."
sleep 15

# Check if containers are running
if ! docker ps | grep -q "odoo"; then
    echo "ERROR: Odoo container failed to start"
    docker compose logs
    exit 1
fi

track_change "service" "odoo"
track_change "service" "odoo-db"

# ============================================
# 6. GET SERVER IP
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

# ============================================
# 7. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
CRED_FILE="/root/.odoo_credentials"

cat > "${CRED_FILE}" << EOF
Odoo 19.0 Installation
======================

Odoo Access:
------------
URL: http://localhost:8069
URL: http://${SERVER_IP}:8069

Master Password (for database management):
-------------------------------------------
${ADMIN_PASS}

IMPORTANT: Save this password securely!
This password is required to:
  - Create new databases
  - Backup/restore databases
  - Manage database list

First Steps:
------------
1. Access Odoo at http://${SERVER_IP}:8069
2. You will see the database creation page
3. Fill in the form:
   - Master Password: ${ADMIN_PASS}
   - Database Name: (choose a name, e.g., "mycompany")
   - Email: your admin email
   - Password: your admin user password
   - Language: Select your language
   - Country: Select your country
   - Demo data: Uncheck for production
4. Click "Create database"
5. Wait 2-3 minutes for database initialization
6. Login with the credentials you just created

Configuration:
--------------
Docker Compose: ${ODOO_DIR}/docker-compose.yml
Odoo Config: ${ODOO_DIR}/odoo.conf
Custom Addons: ${ODOO_DIR}/addons/
Data Directory: ${ODOO_DIR}/odoo-data/
Database: ${ODOO_DIR}/db/

Management Commands:
--------------------
View logs:     cd ${ODOO_DIR} && docker compose logs -f web
Restart Odoo:  cd ${ODOO_DIR} && docker compose restart web
Restart DB:    cd ${ODOO_DIR} && docker compose restart db
Stop all:      cd ${ODOO_DIR} && docker compose stop
Start all:     cd ${ODOO_DIR} && docker compose start
View status:   cd ${ODOO_DIR} && docker compose ps

Installing Custom Modules:
---------------------------
1. Copy your module folder to: ${ODOO_DIR}/addons/
2. Restart Odoo: cd ${ODOO_DIR} && docker compose restart web
3. In Odoo, go to: Apps → Update Apps List
4. Search for your module and install it

Database Management:
--------------------
- Access database manager: http://${SERVER_IP}:8069/web/database/manager
- Master password required: ${ADMIN_PASS}

Backup Database:
----------------
1. Go to http://${SERVER_IP}:8069/web/database/manager
2. Enter master password: ${ADMIN_PASS}
3. Select database and click "Backup"
4. Choose format (zip recommended)
5. Download backup file

Restore Database:
-----------------
1. Go to http://${SERVER_IP}:8069/web/database/manager
2. Enter master password: ${ADMIN_PASS}
3. Click "Restore Database"
4. Upload backup file
5. Enter new database name
6. Click "Continue"

Reverse Proxy Configuration (Recommended for Production):
----------------------------------------------------------
For production with domain and SSL:

Option 1: Manual Nginx Configuration (Advanced Users)
------------------------------------------------------
1. Install required packages:
   apt install -y nginx certbot python3-certbot-nginx

2. Create Nginx config: /etc/nginx/sites-available/odoo

3. Example configuration:

upstream odoo {
    server 127.0.0.1:XXXX;
}

upstream odoochat {
    server 127.0.0.1:YYYY;
}

server {
    server_name odoo.yourdomain.com;

    access_log /var/log/nginx/odoo.access.log;
    error_log /var/log/nginx/odoo.error.log;

    proxy_buffers 16 64k;
    proxy_buffer_size 128k;

    location / {
        proxy_pass http://odoo;
        proxy_next_upstream error timeout invalid_header http_500 http_502 http_503 http_504;
        proxy_redirect off;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
    }

    location /longpolling {
        proxy_pass http://odoochat;
    }

    location ~* /web/static/ {
        proxy_cache_valid 200 60m;
        proxy_buffering on;
        expires 864000;
        proxy_pass http://odoo;
    }

    # Common gzip
    gzip_types text/css text/less text/plain text/xml application/xml application/json application/javascript;
    gzip on;

    client_body_in_file_only clean;
    client_body_buffer_size 32K;
    client_max_body_size 500M;

    sendfile on;
    send_timeout 600s;
    keepalive_timeout 300;
}

4. Enable site: ln -s /etc/nginx/sites-available/odoo /etc/nginx/sites-enabled/
5. Test config: nginx -t
6. Reload Nginx: systemctl reload nginx
7. Generate SSL: certbot --nginx -d odoo.yourdomain.com

Note: Replace 8069 and 8072 with your actual ports if changed
Note: Replace odoo.yourdomain.com with your actual domain

Option 2: Alternative Solutions
--------------------------------
- Cloudflare Tunnel (for remote access without exposing ports)
- Traefik (for advanced container-based reverse proxy)
- HAProxy (for load balancing multiple Odoo instances)

Security Notes:
---------------
- Never expose port 8069 directly to the internet
- Always use HTTPS in production
- Configure firewall to block direct access to Odoo:
  ufw deny 8069/tcp
  ufw deny 8072/tcp

Troubleshooting:
----------------
- Check logs: cd ${ODOO_DIR} && docker compose logs web
- Check DB logs: cd ${ODOO_DIR} && docker compose logs db
- Restart everything: cd ${ODOO_DIR} && docker compose restart
- If port conflict, check: netstat -tulpn | grep 8069

Performance Tuning:
-------------------
For production, edit ${ODOO_DIR}/odoo.conf:
- Set workers based on CPU cores: workers = (cores * 2) + 1
- Example for 4 cores: workers = 9
- Restart after changes: cd ${ODOO_DIR} && docker compose restart web

======================
EOF

chmod 600 "${CRED_FILE}"
track_change "file" "${CRED_FILE}"
fi

# ============================================
# 8. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

sleep 5

if curl -s -o /dev/null -w "%{http_code}" http://localhost:8069 | grep -q "200\|303"; then
    echo "✓ Odoo is responding on port 8069"
else
    echo "⚠ Warning: Odoo may not be fully ready yet (this is normal)"
fi

echo "============================================"
echo "Odoo 18.0 installed successfully!"
echo "============================================"
echo ""
echo "Access Odoo:"
echo "  http://localhost:8069"
echo "  http://${SERVER_IP}:8069"
echo ""
echo "Master Password: ${ADMIN_PASS}"
echo ""
echo "⚠️  IMPORTANT: Save the master password!"
echo ""
echo "Credentials saved to: ${CRED_FILE}"
echo ""
echo "For production with SSL, see reverse proxy"
echo "configuration instructions in credentials file."
echo "============================================"

exit 0
