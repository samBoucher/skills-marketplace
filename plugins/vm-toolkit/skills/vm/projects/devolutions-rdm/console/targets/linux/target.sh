# The Devolutions Console (Avalonia) on the Linux guest (sourced by the VM toolkit's lib/products.sh): a tart VM
# (vmctl.sh), Ubuntu with GNOME and the .NET 10 SDK, which only runs tests: the Console is built on the Mac
# (host-build.sh, linux-arm64), never in the VM. Its tests run in the guest on what the Mac built (dotnet test --no-build).
# Contract: test.sh ends with "TEST EXIT CODE: <n>" (reads $Project, $Filter); launch.sh prints "LAUNCH OK".
GUEST_OS=linux
GUEST_DESC="Ubuntu 24.04 ARM64 (GNOME)"
GOLDEN_IMAGE=base
SHARE_CHECK=Console/Console.Linux.slnf
HOST_BUILD=$TARGET_DIR/host-build.sh
GUEST_TEST=$TARGET_DIR/test.sh
GUEST_LAUNCH=$TARGET_DIR/launch.sh
