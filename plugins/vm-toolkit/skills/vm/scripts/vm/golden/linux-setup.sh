#!/bin/bash
# linux-setup.sh: the Linux golden image, a tart VM named base in <VM root>/linux/tart (vmctl.sh drives any guest OS
# folder that has a tart/ home with tart; guest.os says it is a Linux one). It starts from Cirrus Labs' Ubuntu image
# (Ubuntu server for ARM64, SSH on, user admin with passwordless sudo) and makes it a GNOME desktop for apps the Mac
# built: linux-guest.sh, run in it, says what goes in (the desktop, RDM's runtime dependencies, the .NET 10 SDK to run
# tests, the share's mount, vmt-desktop, the clipboard agent off until vmctl.sh show). Nothing is built in the guest.
# Root CAs in <VM root>/trust/ (*.pem, *.crt: a TLS-inspecting network's, such as Cloudflare WARP's) are trusted
# system-wide in it.
#   linux-setup.sh [--image <OCI ref>] [--clean | --update]
# --image: another Ubuntu (default ghcr.io/cirruslabs/ubuntu:24.04).
# --clean: delete the existing base first. VMs already cloned from it keep running (APFS clones are independent).
# --update: run linux-guest.sh in the existing base again (after a change to it), with no download.
# Needs: tart (brew install openai/tools/tart). The image is ~5 GB to download, once; the desktop ~1 GB more. bash 3.2
# compatible.
set -u
X=$(cd "$(dirname "$0")" && pwd)
VMT_DIR=$(cd "$X/../../.." && pwd)
. "$VMT_DIR/scripts/lib/config.sh"
VM_HOME=${VM_HOME:-$VM_ROOT/linux}
IMAGE=ghcr.io/cirruslabs/ubuntu:24.04 CLEAN=no UPDATE=no
while [ $# -gt 0 ]; do
  case "$1" in
    --image) IMAGE=${2:-}; shift ;;
    --clean) CLEAN=yes ;;
    --update) UPDATE=yes ;;
    *) sed -n '2,14p' "$0" >&2; exit 2 ;;
  esac
  shift
done
die() { echo "linux-setup: $*" >&2; exit 1; }
export TART_HOME=$VM_HOME/tart TART_NO_AUTO_PRUNE=1
command -v tart > /dev/null || die "tart missing: brew install openai/tools/tart"
mkdir -p "$TART_HOME"
# vmctl.sh: a tart folder is a macOS one unless this says otherwise
echo linux > "$VM_HOME/guest.os"
KEY=$VM_HOME/id_ed25519
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N '' -C vmt-linux -f "$KEY" || die "ssh-keygen failed"

if [ "$UPDATE" = yes ]; then
  [ -d "$TART_HOME/vms/base" ] || die "no base in $TART_HOME to update: build it first (no --update)"
else
  if [ -d "$TART_HOME/vms/base" ]; then
    [ "$CLEAN" = yes ] || die "$TART_HOME/vms/base exists: --clean to build it again, --update to set it up again"
    tart delete base || die "could not delete the old base"
  fi
  echo "== cloning $IMAGE (pulls it the first time: ~5 GB)"
  tart clone "$IMAGE" base || die "tart clone failed"
  # The guest grows its file system to the disk at boot. vmctl.sh sizes each clone again (VM_LINUX_CPUS, VM_LINUX_MEM).
  tart set base --cpu 4 --memory 8192 --display 1600x900px --disk-size 60 || die "tart set failed"
fi

echo "== booting base for its setup"
log=$VM_HOME/setup.log
tart run --no-graphics base > "$log" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2> /dev/null' EXIT
ip=$(tart ip --wait 300 base) || die "base got no address in 5 min ($log)"
VM_SSH_HOST=$ip VM_SSH_PORT=22 python3 "$X/../vm.py" wait-ssh 300 > /dev/null || die "base's SSH did not answer in 5 min"

# The image's own password, once, to put the key in: OpenSSH reads it from SSH_ASKPASS.
known=$VM_HOME/setup.known_hosts
rm -f "$known"
if [ "$UPDATE" = yes ]; then
  ssh -i "$KEY" -o UserKnownHostsFile="$known" -o StrictHostKeyChecking=accept-new -o BatchMode=yes "admin@$ip" true \
    || die "the key doesn't open base: --clean to build it again"
else
askpass=$(mktemp) && printf '#!/bin/sh\necho admin\n' > "$askpass" && chmod +x "$askpass"
SSH_ASKPASS=$askpass SSH_ASKPASS_REQUIRE=force DISPLAY=none ssh -o StrictHostKeyChecking=accept-new \
  -o UserKnownHostsFile="$known" -o PreferredAuthentications=password -o NumberOfPasswordPrompts=1 "admin@$ip" \
  'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys' < "$KEY.pub" \
  || { rm -f "$askpass"; die "could not put the key in the guest (password admin)"; }
rm -f "$askpass"
fi

# Root CAs for linux-guest.sh to trust (it removes the copies)
TRUST=$VM_ROOT/trust
if ls "$TRUST"/*.pem "$TRUST"/*.crt > /dev/null 2>&1; then
  echo "== root CAs to trust: $(cd "$TRUST" && ls *.pem *.crt 2> /dev/null | tr '\n' ' ')"
  ssh -i "$KEY" -o UserKnownHostsFile="$known" -o BatchMode=yes "admin@$ip" 'rm -rf /tmp/vmt-trust && mkdir /tmp/vmt-trust' \
    && scp -q -i "$KEY" -o UserKnownHostsFile="$known" -o BatchMode=yes $(ls "$TRUST"/*.pem "$TRUST"/*.crt 2> /dev/null) "admin@$ip:/tmp/vmt-trust/" \
    || die "could not copy the root CAs of $TRUST into the guest"
fi

echo "== the desktop and what the apps need (~10 min; log: $VM_HOME/guest-setup.log)"
ssh -i "$KEY" -o UserKnownHostsFile="$known" -o BatchMode=yes -o ServerAliveInterval=30 "admin@$ip" 'bash -s' \
  < "$X/linux-guest.sh" > "$VM_HOME/guest-setup.log" 2>&1 || die "the guest setup failed: $(tail -3 "$VM_HOME/guest-setup.log")"
tail -2 "$VM_HOME/guest-setup.log"

echo "== shutting it down"
ssh -i "$KEY" -o UserKnownHostsFile="$known" -o BatchMode=yes "admin@$ip" 'sudo systemctl poweroff' > /dev/null 2>&1
i=0
while kill -0 "$pid" 2> /dev/null && [ "$i" -lt 180 ]; do sleep 1; i=$((i + 1)); done
kill -0 "$pid" 2> /dev/null && die "base did not power off in 3 min"
trap - EXIT
rm -f "$known"
# The downloaded image: base holds everything now, and a clone of base is what every VM starts from.
tart prune --entries=caches --older-than=0 > /dev/null 2>&1
echo "base ready: $(du -sh "$TART_HOME/vms/base" | cut -f1) on disk ($TART_HOME/vms/base)"
