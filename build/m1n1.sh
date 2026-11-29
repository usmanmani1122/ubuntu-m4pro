#!/bin/bash
# In the builder container: m1n1.bin from Ubuntu's m1n1 package. The Asahi installer needs an m1n1 to enroll in the new
# boot entry. On the M4 it cannot start; Stage 1 (Aura) replaces it in step 9, so its version does not matter.
set -o errexit -o nounset -o pipefail
cd /tmp
apt-get update -qq
apt-get download -q m1n1
dpkg-deb -x m1n1_*.deb /tmp/m1n1
cp /tmp/m1n1/usr/lib/m1n1/m1n1.bin /work/m1n1.bin
echo "m1n1.bin from Ubuntu's m1n1 $(dpkg-deb -f m1n1_*.deb Version): $(stat -c %s /work/m1n1.bin) bytes"
