#!/bin/bash
# WSL Ubuntu fixes for ZDM 26.1 install
# Apply BEFORE running zdminstall.sh
#
# Ubuntu/WSL is NOT a supported ZDM platform. This exists for lab use only.
# See ../notes/wsl-install-blockers.md for why each fix is needed.

set -euo pipefail

# 1. Fake Oracle Linux system-release (installer reads this file to identify the OS;
#    Ubuntu uses /etc/os-release instead)
[ ! -f /etc/system-release ] && \
  echo "Oracle Linux Server release 8.7" | sudo tee /etc/system-release

# 2. Real dependencies — Debian equivalents of the RPM names ZDM expects
sudo apt-get install -y expect libc6-dev libnsl2 libnsl-dev libncurses6

# 3. Stub binaries so `which <pkg>` resolves for LIBRARY-only packages.
#    These packages ship no executable, so a which-based check can never pass.
#    The libraries themselves are genuinely installed in step 2.
for pkg in glibc-devel libnsl ncurses-libs; do
  [ ! -f /usr/local/bin/$pkg ] && \
    sudo bash -c "echo -e '#!/bin/bash\nexit 0' > /usr/local/bin/$pkg" && \
    sudo chmod +x /usr/local/bin/$pkg
done

# 4. Patch checkInstalledPackage() to drop the `rpm -q` test and rely on `which`.
#    On dpkg systems the rpm test fails for every package regardless of what is installed.
#    Line numbers are for ZDM 26.1 — VERIFY against your build before running:
#      grep -n 'function checkInstalledPackage' ./zdminstall.sh
#      sed -n '2110,2121p' ./zdminstall.sh
#
#    sed -i '2113,2117 s/^/#/' ./zdminstall.sh
#
# Resulting function:
#    function checkInstalledPackage() {
#        packageName=$1
#        which $packageName > /dev/null 2>&1 || return 1
#    #    output=`$rpmCmd -q $packageName | $grepCmd "not installed"`
#    #    if [ "$output" != "" ]; then
#    #        return 1
#    #    fi
#        return 0;
#    }

echo "WSL fixes applied. Now run:"
echo "  bash ./zdminstall.sh setup oraclehome=<home> oraclebase=<base> ziploc=<media.zip> -zdm"
