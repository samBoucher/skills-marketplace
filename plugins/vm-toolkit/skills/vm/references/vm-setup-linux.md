# One-time golden image (Linux on tart)

Linux guests run on tart, like the macOS ones: Apple's Virtualization.framework, with no QEMU or Samba in the way. A
guest OS folder that holds a `tart/` home and a `guest.os` saying `linux` (`<VM root>/linux`) is a tart Linux one, and
everything else stays the same: `vmt init`, `vmt up`, `vmt guest`, the MCP tools, slots, the idle reaper, checkpoints.
`G=<skill dir>/scripts/vm/golden`, `H=~/VMs/factory/linux`.

What differs from the Windows VMs:
- **Clones**: each VM is an APFS clone of the tart VM `base` (instant, copy-on-write), deleted at `down`. A clone
  boots to the desktop in ~20 s.
- **Built on the Mac only**: RDM Linux and the Linux Console are built on the Mac (the target's `HOST_BUILD`,
  `linux-arm64`), never in the guest, so the guest needs no NuGet feed or credentials. The guest has the .NET 10 SDK to
  run the framework-dependent Debug builds and `dotnet test --no-build` on what the Mac built. Size: `VM_LINUX_CPUS` (4)
  and `VM_LINUX_MEM` (8G). No two-VM limit (that one is macOS's licence).
- **The share**: virtiofs, mounted at `/mnt/wt` (`$R` in a guest command) by the image's fstab. Files the guest writes
  are the Mac user's on the Mac.
- **Screen and input**: Virtualization.framework's VNC server, as on macOS (`vnc.py`); the pointer is drawn where
  `vm.py` put it. `win` in `app key` is Super.
- **Guest commands** are bash, over SSH to the VM's own address (192.168.64.x), as `admin`. An app is started in the
  desktop session with `vmt-desktop <command>` (the image's; it takes the session's Wayland, Xwayland and D-Bus
  environment): launch scripts use it.

## 1. Prerequisites (user)
- `brew install openai/tools/tart` (Homebrew asks to `brew trust openai/tools` first).
- Disk: ~10 GB for `base`; clones cost only what they change.
- To build the apps: a .NET 10 SDK on the Mac.

## 2. Build it (unattended, ~15 min)
`$G/linux-setup.sh` (`--clean` builds it again; `--image <OCI ref>` another Ubuntu). It pulls Cirrus Labs' Ubuntu image
(`ghcr.io/cirruslabs/ubuntu:24.04`: Ubuntu server for ARM64, SSH on, `admin` with passwordless sudo), clones it as
`base`, and runs `$G/linux-guest.sh` in it, which says what goes in:
- GNOME (Ubuntu's, Wayland with Xwayland), `admin` signed in automatically, never locked, blanked or asleep, no update
  prompts or first-run tour;
- RDM's `.deb` dependencies (`libwebkit2gtk-4.1-0`, `libsecret-1-0`, `xwayland`, `gnome-keyring`…) and the .NET 10
  SDK, from Ubuntu's archive;
- the hostname `devolutions-vm`: RDM and the Console show their Dev only menu on a machine named `*DEVOLUTIONS*`;
- `admin` elevates (pkexec) without a password, as it sudoes: the Console relaunches itself as root, and an app
  started from SSH has no polkit agent to ask with;
- `spice-vdagent` for the clipboard, off until `vmt show`;
- SSH by key only (`$H/id_ed25519`); the network pinned to systemd-networkd (the desktop's NetworkManager would take
  the link over mid-install and drop the address);
- `xdg-utils`: apps open the browser with `xdg-open` (RDM's Devolutions Server sign-in fails without it);
- the root CAs in `<VM root>/trust/` (`*.pem`, `*.crt`), trusted system-wide (curl, apt, .NET): a TLS-inspecting
  network's, such as Cloudflare WARP's ([Behind Cloudflare WARP](#behind-cloudflare-warp)).

After a change to `linux-guest.sh`, `--update` runs it in the existing `base` again (no download). It then deletes the
downloaded image from tart's cache.

## 3. Check
```
D=$(bash $V/vmt root)/mcp/linux-check
bash $V/vmt init $D /path/to/worktree --product rdm --target linux
bash $V/vmt guest $D build                 # on the Mac
bash $V/vmt up $D && bash $V/vmt guest $D info
bash $V/vmt guest $D app launch; bash $V/vmt guest $D app wait 15; bash $V/vmt guest $D app shot
bash $V/vmt show $D        # TigerVNC, else Screen Sharing
bash $V/vmt down $D
```

## Behind Cloudflare WARP
Skip this on a Mac without WARP. As on macOS ([vm-setup-macos.md](vm-setup-macos.md), section 5), the guest must trust
WARP's root, and some of its traffic only gets through the Mac's own connections:
- Put the root in `<VM root>/trust/` before building (or then `--update`):
  `security find-certificate -c "Devolutions Device Root CA" -p /Library/Keychains/System.keychain > ~/VMs/factory/trust/devolutions-device-root-ca.pem`.
  Linux asks nothing on screen. Chrome and Firefox read their own store (NSS), not the system one: a product that runs
  a browser copies the root there (the DPM extension's `linux-guest-setup.sh`).
- The proxy is `scripts/vm/proxy.mjs` with an SSH reverse tunnel, as on macOS, but Linux has no system-wide proxy that
  .NET follows: start the app with `http_proxy=http://127.0.0.1:3128 https_proxy=http://127.0.0.1:3128
  no_proxy=localhost,127.0.0.1,::1,.local`, and a browser with `--proxy-server=http://127.0.0.1:3128`.

## Checkpoints
`vmt checkpoint` works as on macOS (the VM's clone kept as the tart VM `ck-<name>`). The guest powers off through
systemd, which ends the desktop session first: apps get SIGTERM and save, and none can hold the shutdown up.

## Clipboard
tart gives every VM Virtualization.framework's SPICE agent port; the guest end is `spice-vdagent`, installed with its
daemon masked and its session autostart moved away, so nothing starts it at login. `vmt show` (`vm_show`) starts both:
the clipboard is shared with this Mac's from then until the VM goes down. A VM that only agents drive never shares it.
