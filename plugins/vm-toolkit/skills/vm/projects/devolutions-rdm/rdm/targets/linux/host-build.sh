# Builds RDM Linux (Debug, linux-arm64: the guest's architecture) on the Mac, in the worktree ($WORKTREE), or $PROJECT
# when guest.sh sets it: RemoteDesktopManager under RDM/Linux/RemoteDesktopManager/Clients/RemoteDesktopManager/
# bin/LINUX/Debug/net10.0/linux-arm64/, which launch.sh starts in the guest. The client has no default RID (a plain build
# would get a macOS app host): -r linux-arm64, framework-dependent like the .deb's launcher. SkipResxSorter: the pre-build
# ResxSorter step would rewrite .resx files in the worktree.
# Known (2026-12-08): Devolutions.Jetsocat's .targets pick its binary by the build host's OS (IsOSPlatform), so a Mac build
# ships the macOS jetsocat and not runtimes/linux-arm64/native/jetsocat; what needs jetsocat fails in the guest (GAPS V105).
# No dotnet or no worktree means the harness failed: stop without a BUILD EXIT CODE so the runner reports ERROR.
# --check: exit 0 when this Mac can build it: a .NET 10 SDK (there is no guest build to fall back on).
if [ "${1:-}" = --check ]; then
  v=$(cd "$WORKTREE" && dotnet --version 2> /dev/null) || { echo "no dotnet SDK on this Mac"; exit 1; }
  case "$v" in 10.*) exit 0 ;; *) echo "this Mac's dotnet SDK is $v, not 10.x"; exit 1 ;; esac
fi
command -v dotnet > /dev/null || { echo "no dotnet SDK on this Mac (brew install --cask dotnet-sdk)"; exit; }
cd "$WORKTREE" || exit
start=$(date +%s)
dotnet build "${PROJECT:-RDM/Linux/RemoteDesktopManager/Clients/RemoteDesktopManager/RemoteDesktopManager.csproj}" \
  -r linux-arm64 --self-contained false -p:SkipResxSorter=true -nologo -v:minimal -clp:Summary 2>&1
echo "BUILD EXIT CODE: $? after $(( $(date +%s) - start )) s"
