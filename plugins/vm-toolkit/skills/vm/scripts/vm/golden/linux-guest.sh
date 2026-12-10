#!/bin/bash
# linux-guest.sh: the Linux golden image's setup, run in the guest as admin (passwordless sudo) by linux-setup.sh, over
# SSH (bash -s). Every step can run again (linux-setup.sh --update). It turns Cirrus Labs' Ubuntu server image into a
# desktop for apps the Mac built:
# - GNOME (Ubuntu's, Wayland with Xwayland), admin signed in automatically, never locked, blanked or asleep, no update
#   or first-run prompts over the app under test;
# - the runtime dependencies of RDM's .deb, and the .NET 10 SDK (Ubuntu's archive): it runs the framework-dependent
#   Debug builds and `dotnet test --no-build` on them; nothing is ever built in the guest;
# - the worktree share mounted at /mnt/wt (virtiofs tag wt: vmctl.sh's tart run --dir);
# - vmt-desktop, which starts a command in admin's desktop session from SSH (the targets' launch scripts);
# - spice-vdagent installed but never started: vmctl.sh show starts it, so only a VM a person opens shares this Mac's
#   clipboard;
# - the hostname devolutions-vm: RDM shows its Dev only menu on a machine named *DEVOLUTIONS* (as the Windows and macOS
#   launch scripts turn it on);
# - admin elevates (pkexec) without a prompt, as it sudoes;
# - SSH by key only (the image's password is public);
# - the root CAs linux-setup.sh copied to /tmp/vmt-trust (<VM root>/trust/ on the Mac: a TLS-inspecting network's, such
#   as Cloudflare WARP's), trusted system-wide: curl, apt over HTTPS, .NET (OpenSSL's store). Chrome and Firefox keep
#   stores of their own (NSS);
# - xdg-utils: apps open a browser with xdg-open (RDM's Devolutions Server sign-in fails without it).
set -eux
export DEBIAN_FRONTEND=noninteractive

# Root CAs first, so the HTTPS steps below already go through an inspecting network
if ls /tmp/vmt-trust/* > /dev/null 2>&1; then
  for f in /tmp/vmt-trust/*; do
    n=$(basename "$f"); n=${n%.*}
    sudo install -m 644 "$f" "/usr/local/share/ca-certificates/$n.crt"
  done
  sudo update-ca-certificates
  rm -rf /tmp/vmt-trust
fi

# Updates: none while a clone lives minutes (apt's timers would also hold dpkg's lock against the steps below)
sudo systemctl disable --now unattended-upgrades.service apt-daily.timer apt-daily-upgrade.timer 2> /dev/null || true
sudo systemctl mask apt-daily.service apt-daily-upgrade.service > /dev/null 2>&1 || true

# The network stays systemd-networkd's: the desktop pulls in NetworkManager, and netplan hands the link to it, which
# drops the address mid-install (and the SSH session running it). Pinned to networkd for every en* link.
sudo tee /etc/netplan/90-vmt.yaml > /dev/null <<'EOF'
network:
  version: 2
  renderer: networkd
  ethernets:
    all:
      match: {name: "en*"}
      dhcp4: true
EOF
sudo chmod 600 /etc/netplan/90-vmt.yaml

sudo apt-get update -q
# --no-install-recommends: a desktop without office, games or the update notifier. The .deb's Depends and Recommends:
# libwebkit2gtk-4.1-0, ca-certificates, libsecret-1-0, libudev1, xwayland; gnome-keyring, fuse3, libfido2-1.
sudo apt-get install -y -q --no-install-recommends \
  ubuntu-desktop-minimal gdm3 gnome-shell gnome-terminal nautilus xwayland spice-vdagent \
  libwebkit2gtk-4.1-0 libsecret-1-0 libudev1 ca-certificates gnome-keyring fuse3 libfido2-1 xdg-utils \
  dotnet-sdk-10.0
# What the desktop brought and a test VM never wants: update prompts, the first-run wizard
sudo apt-get purge -y -q update-notifier gnome-initial-setup unattended-upgrades 2> /dev/null || true
sudo systemctl disable NetworkManager.service NetworkManager-wait-online.service 2> /dev/null || true

# admin signed in at boot, on GNOME
sudo tee /etc/gdm3/custom.conf > /dev/null <<'EOF'
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=admin
EOF
sudo systemctl set-default graphical.target

# Never lock, blank, sleep or nag: an agent's screenshot must show the app. System-wide dconf defaults, locked.
sudo mkdir -p /etc/dconf/profile /etc/dconf/db/local.d/locks
printf 'user-db:user\nsystem-db:local\n' | sudo tee /etc/dconf/profile/user > /dev/null
sudo tee /etc/dconf/db/local.d/00-vmt > /dev/null <<'EOF'
[org/gnome/desktop/session]
idle-delay=uint32 0

[org/gnome/desktop/screensaver]
lock-enabled=false
idle-activation-enabled=false

[org/gnome/desktop/lockdown]
disable-lock-screen=true

[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-type='nothing'
sleep-inactive-battery-type='nothing'
idle-dim=false

[org/gnome/desktop/notifications]
show-banners=false

[org/gnome/shell]
welcome-dialog-last-shown-version='999'

[org/gnome/software]
download-updates=false
allow-updates=false
EOF
printf '/org/gnome/desktop/session/idle-delay\n/org/gnome/desktop/screensaver/lock-enabled\n' \
  | sudo tee /etc/dconf/db/local.d/locks/00-vmt > /dev/null
sudo dconf update
# GNOME's first-login tour, once per user
mkdir -p ~/.config && echo yes > ~/.config/gnome-initial-setup-done

# The worktree, mounted by its virtiofs tag; nofail: a boot without the share (this setup's) goes on
sudo mkdir -p /mnt/wt
grep -q '^wt /mnt/wt ' /etc/fstab || echo 'wt /mnt/wt virtiofs rw,nofail 0 0' | sudo tee -a /etc/fstab > /dev/null

# vmt-desktop <command> [<arg>...]: starts it detached in admin's desktop session, with that session's environment
# (Wayland and Xwayland displays, D-Bus, XDG), from an SSH session that has none of it. Extra variables set before it
# (GDK_BACKEND=... vmt-desktop ...) pass through. Output: /tmp/vmt-desktop.log.
sudo tee /usr/local/bin/vmt-desktop > /dev/null <<'EOF'
#!/bin/bash
[ $# -gt 0 ] || { echo "usage: vmt-desktop <command> [<arg>...]" >&2; exit 2; }
export XDG_RUNTIME_DIR=/run/user/$(id -u)
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
for _ in $(seq 1 60); do
  env=$(systemctl --user show-environment 2> /dev/null | grep -E '^(DISPLAY|WAYLAND_DISPLAY|XAUTHORITY|XDG_[A-Z_]+|DESKTOP_SESSION|GNOME_[A-Z_]+|GDMSESSION)=')
  echo "$env" | grep -q '^DISPLAY=' && break
  sleep 1
done
echo "$env" | grep -q '^DISPLAY=' || { echo "vmt-desktop: no desktop session for $(id -un) (is GNOME up?)" >&2; exit 1; }
while IFS= read -r line; do eval "export $line"; done <<< "$env"
setsid -f "$@" > /tmp/vmt-desktop.log 2>&1 < /dev/null
EOF
sudo chmod 755 /usr/local/bin/vmt-desktop

# The clipboard agent: its daemon and its per-session autostart off; vmctl.sh show starts both
sudo systemctl disable spice-vdagentd.service spice-vdagentd.socket 2> /dev/null || true
sudo systemctl mask spice-vdagentd.socket > /dev/null 2>&1 || true
[ -f /etc/xdg/autostart/spice-vdagent.desktop ] && sudo mv /etc/xdg/autostart/spice-vdagent.desktop /usr/local/share/spice-vdagent.desktop.off

# admin elevates without a prompt, as it sudoes without one: the Console relaunches itself as root through pkexec, and
# a process started from SSH (vmt-desktop) is outside GNOME's session, so polkit has no agent to ask the password with.
# As the Windows launch runs the Console elevated (RunLevel Highest) without a UAC prompt.
sudo tee /etc/polkit-1/rules.d/49-vmt-admin.rules > /dev/null <<'EOF'
// vmt: admin elevates without a prompt (pkexec), as it sudoes without one
polkit.addRule(function (action, subject) {
  if (subject.user == "admin") return polkit.Result.YES;
});
EOF

sudo hostnamectl set-hostname devolutions-vm
grep -q devolutions-vm /etc/hosts || echo '127.0.1.1 devolutions-vm' | sudo tee -a /etc/hosts > /dev/null

# SSH by key only: the vanilla password is public
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' | sudo tee /etc/ssh/sshd_config.d/100-vmt.conf > /dev/null

sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/* /var/tmp/vmt-install.log
. /etc/os-release && echo "$PRETTY_NAME, dotnet $(dotnet --version)"
df -h / | tail -1
