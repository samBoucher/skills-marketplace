# Starts the Debug build from the shared worktree ($R, set by vmssh) in the guest's desktop session (admin, signed in
# automatically): vmt-desktop, from the golden image (golden/linux-setup.sh), runs it there with the session's
# environment. A running instance is stopped first, so a launch after a build starts the new one.
app="$R/Console/artifacts/bin/Console.Linux/debug_linux-arm64/Devolutions.Console"
[ -x "$app" ] || { echo "Not built yet: $app"; exit 1; }
# sudo: the running Console is the elevated relaunch, root's (admin sudoes without a password)
sudo pkill -f "^$app" && sleep 2
vmt-desktop "$app" || exit 1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -f "^$app" > /dev/null && { echo "LAUNCH OK"; exit 0; }
  sleep 1
done
echo "Devolutions.Console did not start"
