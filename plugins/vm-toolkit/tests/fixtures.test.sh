#!/bin/bash
# fixtures.test.sh: lib/fixtures.sh through vmt (fixture new, list, show, apply --fixture) and guest.sh (app type
# --secret), in a throwaway VM_FIXTURES, on fake VM tools. Checks that no secret is ever printed, logged or passed as an
# argument: it reaches vm.py on stdin only. No VM.
#   tests/fixtures.test.sh
# bash 3.2 compatible.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SKILL=$(cd "$HERE/../skills/vm" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/vmt-fixtures-test.XXXXXX")
trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "✓ $1"; else FAILS=$((FAILS + 1)); echo "✗ $1: wanted '$3', got '$2'"; fi; }

cp -R "$SKILL" "$T/skill"
cp "$HERE/fakes/vm/vmctl.sh" "$HERE/fakes/vm/vmssh" "$T/skill/scripts/vm/"
cat > "$T/skill/scripts/vm/vm.py" <<'PY'
import os, sys
st = os.environ["FAKE_STATE"]
open(os.path.join(st, "vmpy.log"), "a").write("vm.py " + " ".join(sys.argv[1:]) + "\n")
if sys.argv[1:] == ["type", "-"]:
    open(os.path.join(st, "typed"), "w").write(sys.stdin.read())
PY
cat > "$T/skill/scripts/apply.sh" <<'SH'
#!/bin/bash
echo "apply.sh $*" >> "$FAKE_STATE/apply.log"
SH
chmod +x "$T/skill/scripts/vm/"* "$T/skill/scripts/apply.sh"
mkdir -p "$T/state" "$T/vmrun"
export FAKE_STATE=$T/state VM_FIXTURES=$T/fixtures VMT_USER_CONFIG=/dev/null FACTORY_USER_CONFIG=/dev/null
VMT="$T/skill/scripts/vmt"
SECRET='p4ss w0rd"$x'

echo "fixture new, list, show"
check "no fixtures yet" "$("$VMT" fixture list | grep -c 'no fixtures')" 1
"$VMT" fixture new hyrule > /dev/null
check "new makes the folder from the template" "$(ls "$T/fixtures/hyrule" | tr '\n' ' ')" "check.ps1.example fixture.md secrets.env "
check "secrets.env is the owner's only" "$(stat -f %Lp "$T/fixtures/hyrule/secrets.env") $(stat -f %Lp "$T/fixtures/hyrule")" "600 700"
check "a bad name is refused" "$("$VMT" fixture new 'Bad Name' > /dev/null 2>&1; echo $?)" 2
check "a new one says its description is missing" "$("$VMT" fixture list | head -1)" "- hyrule: (no description yet: fill $T/fixtures/hyrule/fixture.md)"
sed -i '' -e 's|^description: .*|description: A DVLS instance. Use when a test needs a DVLS data source.|' \
  -e 's|^url: .*|url: https://dvls.example/hyrule|' -e 's|^products: .*|products: rdm console|' \
  -e 's|^access: .*|access: read-only (use it, never change it)|' "$T/fixtures/hyrule/fixture.md"
"$VMT" fixture new lab-sql > /dev/null
sed -i '' -e 's|^description: .*|description: A SQL Server. Use for the console.|' -e 's|^products: .*|products: console|' \
  -e 's|^url: .*|url:|' -e 's|^access: .*|access: scratch|' "$T/fixtures/lab-sql/fixture.md"
printf 'USERNAME=qa-zelda\nPASSWORD="%s"\n' "$SECRET" > "$T/fixtures/hyrule/secrets.env"
out=$("$VMT" fixture list --product rdm)
check "list: name and description, like skills, then products, access, url and the secrets' names" "$out" \
"- hyrule: A DVLS instance. Use when a test needs a DVLS data source.
  products: rdm console; access: read-only; url: https://dvls.example/hyrule; secrets: USERNAME, PASSWORD"
check "list --product keeps the product's" "$("$VMT" fixture list --product console | grep -c '^- ')" 2
check "a body line is not a field" "$(printf -- '---\nname: x\n---\ndescription: body\n' > "$T/f.md"; . "$T/skill/scripts/lib/fixtures.sh"; fx_field "$T/f.md" description)" ""
out=$("$VMT" fixture show hyrule)
check "show: the whole fixture.md and the secrets' names" "$(echo "$out" | grep -c -e '^description: A DVLS' -e '^## Use' -e '^secrets .*USERNAME, PASSWORD$')" 3
check "neither prints a secret" "$( { "$VMT" fixture list; "$VMT" fixture show hyrule; } | grep -c -e qa-zelda -e p4ss)" 0
printf 'USERNAME=qa-zelda\nPASSWORD=\n' > "$T/fixtures/hyrule/secrets.env"
check "an empty secret is listed as such" "$("$VMT" fixture list --product rdm | tail -1 | sed 's/.*secrets: //')" "USERNAME, PASSWORD (empty)"
printf 'USERNAME=qa-zelda\nPASSWORD="%s"\n' "$SECRET" > "$T/fixtures/hyrule/secrets.env"

echo "app type --secret"
"$T/skill/scripts/vm/vmctl.sh" up "$T/vmrun" > /dev/null
printf "WORKTREE='%s'\nGUEST_BUILD=''\nGUEST_TEST=''\nGUEST_BUILD_MIN=1\nAPP_SHOT_CAP=2\n" "$T" > "$T/vmrun/guest.conf"
G() { bash "$T/skill/scripts/guest.sh" "$T/vmrun" "$@"; }
out=$(G app type --secret hyrule.PASSWORD 2>&1)
check "it types the value, quotes dropped" "$(cat "$T/state/typed")" "$SECRET"
check "it says which secret, not its value" "$out" "typed hyrule.PASSWORD"
check "the value is not in vm.py's arguments" "$(grep -c p4ss "$T/state/vmpy.log")" 0
rm -f "$T/state/typed"
out=$(G app type --secret hyrule.TOKEN 2>&1); rc=$?
check "a missing key fails and names the ones it has" "$rc $(echo "$out" | grep -c 'has no TOKEN (it has: USERNAME PASSWORD')" "1 1"
out=$(G app type --secret nope.PASSWORD 2>&1); rc=$?
check "a missing fixture fails" "$rc $(echo "$out" | grep -c 'no fixture nope')" "1 1"
G app type --secret hyrule > /dev/null 2>&1
check "a secret without a key is a usage error" "$?" 2
check "nothing typed on a failure" "$([ -e "$T/state/typed" ] && echo typed || echo none)" none
G app type hello world > /dev/null 2>&1
check "plain type still passes its text" "$(tail -1 "$T/state/vmpy.log")" "vm.py type hello world"

echo "apply --fixture"
"$VMT" apply "$T/vmrun" --fixture hyrule > /dev/null 2>&1
check "it applies the fixture's folder to C:\\factory\\fixtures\\<name>" "$(cat "$T/state/apply.log")" \
  "apply.sh $T/fixtures/hyrule C:\\factory\\fixtures\\hyrule"
out=$("$VMT" apply "$T/vmrun" --fixture nope 2>&1); rc=$?
check "an unknown fixture is refused" "$rc $(echo "$out" | grep -c 'no fixture nope')" "1 1"

[ "$FAILS" -eq 0 ] && echo "fixtures: all passed" || { echo "fixtures: $FAILS failed"; exit 1; }
