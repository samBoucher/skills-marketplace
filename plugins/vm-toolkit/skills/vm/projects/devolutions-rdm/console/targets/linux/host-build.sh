# Builds the Devolutions Console (Avalonia) for Linux on the Mac, in the worktree ($WORKTREE), from the Linux solution
# filter, or $PROJECT when guest.sh sets it: Console.Linux.csproj picks linux-<host arch> itself (linux-arm64 on an Apple
# Silicon Mac, the guest's), into Console/artifacts/bin/Console.Linux/debug_linux-arm64/, which launch.sh starts. Checked
# 2026-12-08: 0 errors in 17 s, every native file a Linux ARM64 one.
# DefaultAppHostRuntimeIdentifier: a plain net10.0 test project (Console.Shared.Tests) would get a macOS app host, and
# xUnit v3 starts a test assembly through its own executable in the guest. RdmTrimDebugOutput=false: RDM's
# Directory.Build.targets keeps only the build machine's runtimes/ natives in a portable Debug project, so a Mac build
# would ship osx natives where the guest needs linux-arm64 ones.
# No dotnet or no worktree means the harness failed: stop without a BUILD EXIT CODE so the runner reports ERROR.
# --check: exit 0 when this Mac can build it: a .NET 10 SDK (there is no guest build to fall back on).
if [ "${1:-}" = --check ]; then
  v=$(cd "$WORKTREE" && dotnet --version 2> /dev/null) || { echo "no dotnet SDK on this Mac"; exit 1; }
  case "$v" in 10.*) exit 0 ;; *) echo "this Mac's dotnet SDK is $v, not 10.x"; exit 1 ;; esac
fi
command -v dotnet > /dev/null || { echo "no dotnet SDK on this Mac (brew install --cask dotnet-sdk)"; exit; }
cd "$WORKTREE" || exit
start=$(date +%s)
dotnet build "${PROJECT:-Console/Console.Linux.slnf}" -p:RdmTrimDebugOutput=false \
  -p:DefaultAppHostRuntimeIdentifier=linux-$(uname -m | sed 's/x86_64/x64/') -nologo -v:minimal -clp:Summary 2>&1
echo "BUILD EXIT CODE: $? after $(( $(date +%s) - start )) s"
