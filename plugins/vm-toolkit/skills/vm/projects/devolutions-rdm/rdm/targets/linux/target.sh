# RDM on the Linux guest (sourced by the VM toolkit's lib/products.sh): a tart VM (vmctl.sh), Ubuntu with GNOME and RDM's
# runtime dependencies, no SDK. The Mac builds the app (host-build.sh, linux-arm64); the guest only runs it, from the
# shared worktree. No guest build: RDM Linux is built on the Mac, never in the VM. No guest tests: the Linux solution has
# no test project.
GUEST_OS=linux
GUEST_DESC="Ubuntu 24.04 ARM64 (GNOME)"
GOLDEN_IMAGE=base
SHARE_CHECK=RemoteDesktopManagerLinux.sln
HOST_BUILD=$TARGET_DIR/host-build.sh
GUEST_LAUNCH=$TARGET_DIR/launch.sh
