#!/bin/bash
# fixtures.test.sh: lib/fixtures.sh through vmt (fixture new, list, show, secret, apply --fixture) and guest.sh (app
# type --secret), in a throwaway VM_FIXTURES, on fake VM tools and a fake Keychain (VM_SECURITY: a security(1) that keeps
# its items in files and logs its arguments). Checks that no secret is ever printed, logged or passed as an argument: it
# reaches the Keychain and vm.py on stdin only. No VM, and never the real Keychain.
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
cat > "$T/security" <<'PY'
#!/usr/bin/env python3
import os, shlex, sys
kc = os.path.join(os.environ["FAKE_STATE"], "kc")
os.makedirs(kc, exist_ok=True)
open(os.path.join(os.environ["FAKE_STATE"], "security.log"), "a").write(" ".join(sys.argv[1:]) + "\n")
def run(a):
    o = {a[i]: a[i + 1] if i + 1 < len(a) else "" for i in range(1, len(a)) if a[i].startswith("-")}
    f = os.path.join(kc, (o.get("-s", "") + "|" + o.get("-a", "")).replace("/", "_"))
    if a[0] == "add-generic-password":
        open(f, "w").write(o["-w"])
    elif a[0] == "find-generic-password":
        if not os.path.exists(f):
            sys.exit(44)
        if "-w" in a:
            print(open(f).read())
    elif a[0] == "delete-generic-password":
        if not os.path.exists(f):
            sys.exit(44)
        os.remove(f)
if sys.argv[1:] == ["-i"]:
    for line in sys.stdin:
        run(shlex.split(line))
else:
    run(sys.argv[1:])
PY
chmod +x "$T/skill/scripts/vm/"* "$T/skill/scripts/apply.sh" "$T/security"
mkdir -p "$T/state" "$T/vmrun"
export FAKE_STATE=$T/state VM_FIXTURES=$T/fixtures VM_SECURITY=$T/security VM_OSASCRIPT=/usr/bin/false VMT_USER_CONFIG=/dev/null FACTORY_USER_CONFIG=/dev/null
VMT="$T/skill/scripts/vmt"
SECRET='p4ss w0rd"$x\\y'

echo "fixture new, list, show"
check "no fixtures yet" "$("$VMT" fixture list | grep -c 'no fixtures')" 1
"$VMT" fixture new hyrule > /dev/null
check "new makes the folder from the template, no credentials in it" "$(ls "$T/fixtures/hyrule" | tr '\n' ' ')" "check.ps1.example fixture.md "
check "the folder is the owner's only" "$(stat -f %Lp "$T/fixtures/hyrule")" 700
check "a bad name is refused" "$("$VMT" fixture new 'Bad Name' > /dev/null 2>&1; echo $?)" 2
check "a new one says its description is missing" "$("$VMT" fixture list | head -1)" "- hyrule: (no description yet: fill $T/fixtures/hyrule/fixture.md)"
sed -i '' -e 's|^description: .*|description: A DVLS instance. Use when a test needs a DVLS data source.|' \
  -e 's|^url: .*|url: https://dvls.example/hyrule|' -e 's|^products: .*|products: rdm console|' \
  -e 's|^access: .*|access: read-only (use it, never change it)|' -e 's|^secrets: .*|secrets: USERNAME PASSWORD|' \
  "$T/fixtures/hyrule/fixture.md"
"$VMT" fixture new lab-sql > /dev/null
sed -i '' -e 's|^description: .*|description: A SQL Server. Use for the console.|' -e 's|^products: .*|products: console|' \
  -e 's|^url: .*|url:|' -e 's|^access: .*|access: scratch|' -e 's|^secrets: .*|secrets:|' "$T/fixtures/lab-sql/fixture.md"
check "a credential not set yet says so" "$("$VMT" fixture list --product rdm | tail -1 | sed 's/.*secrets: //')" \
  "USERNAME (not set), PASSWORD (not set)"

echo "fixture secret: the Keychain"
check "the dialog cancelled saves nothing" "$("$VMT" fixture secret hyrule PASSWORD 2>&1; echo "rc=$?")" "cancelled: nothing saved
rc=1"
out=$(printf %s "$SECRET" | "$VMT" fixture secret hyrule PASSWORD --stdin 2>&1)
check "saved, by name only" "$out" "saved hyrule.PASSWORD in the login Keychain"
check "in the Keychain as itself" "$(cat "$T/state/kc/vm-toolkit fixture hyrule|PASSWORD")" "$SECRET"
check "never in security's arguments" "$(grep -c p4ss "$T/state/security.log")" 0
echo qa-zelda | "$VMT" fixture secret hyrule USERNAME --stdin > /dev/null
check "an empty value is refused" "$(printf '' | "$VMT" fixture secret hyrule TOKEN --stdin 2>&1)" "empty: nothing saved"
check "a bad key is a usage error" "$("$VMT" fixture secret hyrule password > /dev/null 2>&1; echo $?)" 2
check "an unknown fixture is refused" "$(echo x | "$VMT" fixture secret nope PASSWORD --stdin 2>&1)" "no fixture nope on this machine (vmt fixture list)"
out=$("$VMT" fixture list --product rdm)
check "list: name and description, like skills, then products, access, url and the secrets' names" "$out" \
"- hyrule: A DVLS instance. Use when a test needs a DVLS data source.
  products: rdm console; access: read-only; url: https://dvls.example/hyrule; secrets: USERNAME (Keychain), PASSWORD (Keychain)"
check "list --product keeps the product's" "$("$VMT" fixture list --product console | grep -c '^- ')" 2
check "a body line is not a field" "$(printf -- '---\nname: x\n---\ndescription: body\n' > "$T/f.md"; . "$T/skill/scripts/lib/fixtures.sh"; fx_field "$T/f.md" description)" ""
out=$("$VMT" fixture show hyrule)
check "show: the whole fixture.md and the secrets' names" "$(echo "$out" | grep -c -e '^description: A DVLS' -e '^## Use' -e '^secrets .*USERNAME (Keychain), PASSWORD (Keychain)$')" 3
check "neither prints a secret" "$( { "$VMT" fixture list; "$VMT" fixture show hyrule; } | grep -c -e qa-zelda -e p4ss)" 0

echo "app type --secret"
"$T/skill/scripts/vm/vmctl.sh" up "$T/vmrun" > /dev/null
printf "WORKTREE='%s'\nGUEST_BUILD=''\nGUEST_TEST=''\nGUEST_BUILD_MIN=1\nAPP_SHOT_CAP=2\n" "$T" > "$T/vmrun/guest.conf"
G() { bash "$T/skill/scripts/guest.sh" "$T/vmrun" "$@"; }
out=$(G app type --secret hyrule.PASSWORD 2>&1)
check "it types the Keychain's value" "$(cat "$T/state/typed")" "$SECRET"
check "it says which secret, not its value" "$out" "typed hyrule.PASSWORD"
check "the value is not in vm.py's arguments" "$(grep -c p4ss "$T/state/vmpy.log")" 0
"$VMT" fixture secret hyrule PASSWORD --rm > /dev/null
printf 'PASSWORD="from-file"\n' > "$T/fixtures/hyrule/secrets.env"
G app type --secret hyrule.PASSWORD > /dev/null 2>&1
check "without a Keychain item, a secrets.env's value, quotes dropped" "$(cat "$T/state/typed") $("$VMT" fixture list --product rdm | tail -1 | sed 's/.*secrets: //')" \
  "from-file USERNAME (Keychain), PASSWORD (secrets.env)"
rm -f "$T/state/typed" "$T/fixtures/hyrule/secrets.env"
out=$(G app type --secret hyrule.PASSWORD 2>&1); rc=$?
check "a credential set nowhere fails and says who sets it" "$rc $(echo "$out" | grep -c 'not set: a person runs vmt fixture secret hyrule PASSWORD')" "1 1"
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
