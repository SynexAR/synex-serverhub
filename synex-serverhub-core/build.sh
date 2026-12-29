#!/bin/bash

set -e

echo "Building Synex ServerHub Core package..."

# Clean previous builds
rm -rf debian/synex-serverhub-core
rm -f ../synex-serverhub-core_*.deb
rm -f ../synex-serverhub-core_*.changes
rm -f ../synex-serverhub-core_*.buildinfo

# Build package
dpkg-buildpackage -us -uc

echo ""
echo "Package built successfully!"
echo "Install with: sudo dpkg -i ../synex-serverhub-core_1.0.0_all.deb"
echo "Or: sudo apt install ../synex-serverhub-core_1.0.0_all.deb"
