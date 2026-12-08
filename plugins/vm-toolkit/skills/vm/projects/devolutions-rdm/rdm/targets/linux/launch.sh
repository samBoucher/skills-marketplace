# Starts the Debug build from the shared worktree ($R, set by vmssh) in the guest's desktop session (admin, signed in
# automatically): vmt-desktop, from the golden image (golden/linux-setup.sh), runs it there with the session's
# environment. A running instance is stopped first, so a launch after a build starts the new one. The environment is the
# .deb launcher's (GDK_BACKEND=x11 for WebKitGTK; W^X off, as it ships). The Dev only menu shows on a machine named
# *DEVOLUTIONS*, as the guest is (devolutions-vm).
app="$R/RDM/Linux/RemoteDesktopManager/Clients/RemoteDesktopManager/bin/LINUX/Debug/net10.0/linux-arm64/RemoteDesktopManager"
[ -x "$app" ] || { echo "Not built yet: $app"; exit 1; }
# By path: Linux cuts a process name to 15 characters ("RemoteDesktopMa").
pkill -f "^$app" && sleep 2
GDK_BACKEND=x11 DOTNET_EnableWriteXorExecute=0 vmt-desktop "$app" || exit 1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -f "^$app" > /dev/null && { echo "LAUNCH OK"; exit 0; }
  sleep 1
done
echo "RemoteDesktopManager did not start"
