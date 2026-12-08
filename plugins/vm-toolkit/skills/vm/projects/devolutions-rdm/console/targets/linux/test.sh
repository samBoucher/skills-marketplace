# Runs one test project in place on $R (the shared worktree), on what the Mac built: inputs, set by guest.sh: $Project,
# $Filter, $NoBuild (always set: this target builds on the Mac only, and a restore in the guest would rewrite obj/ with
# the guest's paths).
sudo pkill -f "^$R/Console/artifacts/bin/Console.Linux/" && sleep 1
# No share means the harness failed: stop without a TEST EXIT CODE so the runner reports ERROR, not the change's FAIL.
cd "$R" || exit
start=$(date +%s)
args=(test "$Project" -nologo -v:minimal --no-build)
[ -n "$Filter" ] && args+=(--filter "$Filter")
dotnet "${args[@]}" 2>&1 | tee /var/tmp/vmt-test.log
echo "TEST EXIT CODE: ${PIPESTATUS[0]} after $(( $(date +%s) - start )) s"
