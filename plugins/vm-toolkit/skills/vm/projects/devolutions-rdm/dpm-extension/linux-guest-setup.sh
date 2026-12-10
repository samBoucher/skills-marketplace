#!/bin/bash
# linux-guest-setup.sh: the DPM extension's system-level pieces in a Linux guest of the vm-toolkit (a clone, or base
# itself, booted with tart run).
#   linux-guest-setup.sh <guest ip> <CfT folder>
# Copies in Chrome for Testing for Linux ARM64 (Playwright's build: the chrome-linux-arm64 folder, README.md says how to
# fetch it) as ~/cft with an AppArmor profile (Ubuntu 24.04 blocks the user namespaces Chrome's sandbox needs), and
# copies the root CAs the base trusts system-wide (/usr/local/share/ca-certificates: Cloudflare WARP's, put there by
# linux-setup.sh from <VM root>/trust/) into the user's NSS store, the only one Chrome on Linux reads. Why each step:
# README.md beside it.
set -eu
IP=${1:?usage: linux-guest-setup.sh <guest ip> <CfT folder>}
CFT=${2:?usage: linux-guest-setup.sh <guest ip> <CfT folder>}
V=${VMT_SCRIPTS:-$(cd "$(dirname "$0")/../../../scripts" && pwd)}
H=$(bash "$V/vmt" root)/linux
SSHO="-i $H/id_ed25519 -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o LogLevel=ERROR -o ConnectTimeout=10"
[ -x "$CFT/chrome" ] || { echo "no Chrome for Testing in $CFT (README.md, Chrome for Testing)"; exit 1; }

rsync -a --delete -e "ssh $SSHO" "$CFT/" "admin@$IP:/home/admin/cft/"
ssh $SSHO "admin@$IP" 'bash -s' <<'EOF'
set -e
if ! command -v certutil > /dev/null; then
  sudo apt-get update -q > /tmp/apt.log 2>&1
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libnss3-tools >> /tmp/apt.log 2>&1
  sudo apt-get clean; sudo rm -rf /var/lib/apt/lists/*
fi
mkdir -p ~/.pki/nssdb
[ -f ~/.pki/nssdb/cert9.db ] || certutil -d sql:$HOME/.pki/nssdb -N --empty-password
for crt in /usr/local/share/ca-certificates/*.crt; do
  [ -f "$crt" ] || continue
  name=$(basename "$crt" .crt)
  certutil -d sql:$HOME/.pki/nssdb -L -n "$name" > /dev/null 2>&1 || certutil -d sql:$HOME/.pki/nssdb -A -t "C,," -n "$name" -i "$crt" \
    || echo "NSS already holds $name under another name"
done
sudo tee /etc/apparmor.d/cft > /dev/null <<'AA'
# Chrome for Testing in ~/cft (DPM extension VM setup): Ubuntu 24.04 blocks unprivileged user namespaces, which Chrome's
# sandbox needs. Same shape as Ubuntu's own profile for Chrome.
abi <abi/4.0>,
include <tunables/global>

profile cft /home/admin/cft/chrome flags=(unconfined) {
  userns,
  include if exists <local/cft>
}
AA
sudo apparmor_parser -r /etc/apparmor.d/cft
echo "guest-setup: $(ls /usr/local/share/ca-certificates/*.crt 2> /dev/null | wc -l | tr -d ' ') root CA(s) in NSS, Chrome for Testing $(~/cft/chrome --version 2> /dev/null | awk '{print $NF}') in ~/cft, AppArmor profile loaded"
EOF
