#!/bin/bash
#
# Synex ServerHub - Netdata Module Build Script
# Construye el paquete binario para synex-serverhub-modules-netdata
#

set -e

# Colores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PKG_NAME="synex-serverhub-modules-netdata"
PKG_VERSION="$(dpkg-parsechangelog -S Version)"

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}  ServerHub Netdata Module - Build${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Verificar dependencias de build
echo -e "${YELLOW}[1/5]${NC} Verificando dependencias de build..."
for tool in dpkg-buildpackage fakeroot dpkg-parsechangelog; do
    if ! command -v "$tool" > /dev/null 2>&1; then
        echo -e "${RED}ERROR:${NC} $tool no encontrado"
        echo "Instalar con: sudo apt install build-essential devscripts debhelper fakeroot"
        exit 1
    fi
done
echo -e "${GREEN}✓${NC} Dependencias OK"
echo ""

# Verificar archivos requeridos
echo -e "${YELLOW}[2/5]${NC} Verificando archivos requeridos..."
required_files=(
    "usr/share/serverhub/modules/netdata/module.yaml"
    "usr/share/serverhub/modules/netdata/pre-install.sh"
    "usr/share/serverhub/modules/netdata/install.sh"
    "usr/share/serverhub/modules/netdata/uninstall.sh"
    "debian/changelog"
    "debian/control"
    "debian/copyright"
    "debian/install"
    "debian/rules"
)

for file in "${required_files[@]}"; do
    if [ ! -f "$file" ]; then
        echo -e "${RED}ERROR:${NC} Archivo faltante: $file"
        exit 1
    fi
done
echo -e "${GREEN}✓${NC} Todos los archivos presentes"
echo ""

# Limpiar builds anteriores
echo -e "${YELLOW}[3/5]${NC} Limpiando builds anteriores..."
rm -rf debian/.debhelper \
       debian/${PKG_NAME} \
       debian/files \
       debian/debhelper-build-stamp \
       debian/*.debhelper*

rm -f ../${PKG_NAME}_*.deb \
      ../${PKG_NAME}_*.buildinfo \
      ../${PKG_NAME}_*

echo -e "${GREEN}✓${NC} Limpieza completada"
echo ""

# Configurar permisos
echo -e "${YELLOW}[4/5]${NC} Configurando permisos..."
chmod +x usr/share/serverhub/modules/netdata/pre-install.sh
chmod +x usr/share/serverhub/modules/netdata/install.sh
chmod +x usr/share/serverhub/modules/netdata/uninstall.sh
chmod +x debian/rules
echo -e "${GREEN}✓${NC} Permisos configurados"
echo ""

# Construir el paquete
echo -e "${YELLOW}[5/5]${NC} Construyendo paquete..."
echo ""
dpkg-buildpackage -us -uc
echo ""
echo -e "${GREEN}✓${NC} Paquete construido exitosamente"
echo ""

# Mostrar resultado
DEB_FILE="$(ls ../${PKG_NAME}_${PKG_VERSION}_*.deb 2>/dev/null | head -n1)"

if [ -f "$DEB_FILE" ]; then
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  BUILD COMPLETADO EXITOSAMENTE${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo -e "${BLUE}Información del paquete:${NC}"
    dpkg-deb -I "$DEB_FILE" | grep -E "Package:|Version:|Architecture:|Depends:" || true
    echo ""
    echo -e "${BLUE}Archivo generado:${NC}"
    ls -lh "$DEB_FILE"
    echo ""
    echo -e "${BLUE}Para instalar:${NC}"
    echo "  sudo apt install ./$DEB_FILE"
    echo ""
else
    echo -e "${RED}========================================${NC}"
    echo -e "${RED}  ERROR EN BUILD${NC}"
    echo -e "${RED}========================================${NC}"
    echo ""
    echo "No se generó el archivo .deb"
    ls -lh ../${PKG_NAME}_*.deb 2>/dev/null || echo "  (ningún archivo .deb encontrado)"
    exit 1
fi
