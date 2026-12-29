#!/bin/bash
set -e

echo "Building synex-serverhub-modules-docker package..."

# Clean
rm -rf debian/synex-serverhub-modules-docker
rm -f ../synex-serverhub-modules-docker_*.deb

# Build
dpkg-buildpackage -us -uc -b

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-docker_1.0.0_all.deb"
