# fixtures.sh: test fixtures kept on this machine, never in a repo: a server, a data source or an account a VM can use,
# and its credentials. Sourced by vmt and guest.sh (bash 3.2). They work like skills: an agent reads the list (each one's
# name and description, which says when it applies), then the whole fixture.md of the ones its test needs. One folder
# each, $VM_FIXTURES/<name>/:
#   fixture.md     frontmatter (name, description, url, products, access) and a body (how to use it, what is in it):
#                  agents read it, so never a secret in it
#   secrets.env    KEY=value lines (USERNAME, PASSWORD...), mode 600: never printed, never in a prompt or a log; an agent
#                  types a value into the guest with `app type --secret <name>.<KEY>` without seeing it
#   check.ps1, apply.ps1, data files (optional): what `vmt apply <vm dir> --fixture <name>` runs in the guest, as any
#                  setup folder (apply.sh); the whole folder is copied there, secrets.env too
# Set before sourcing: VMT_DIR (the skill folder), for fx_new's template.

VM_FIXTURES=${VM_FIXTURES:-$HOME/.vm-toolkit/fixtures}
export VM_FIXTURES

fx_name_ok() { case "${1:-}" in ''|-*|*[!a-z0-9-]*) return 1 ;; esac; }
fx_dir() { echo "$VM_FIXTURES/$1"; }
# fx_field <fixture.md> <key>: a frontmatter field (between the first two --- lines)
fx_field() {
  awk -v k="$2" 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit }
    NR > 1 && index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^ +/, "", v); print v; exit }' "$1" 2> /dev/null
}
fx_secrets_line() { fx_keys "$1" | sed 's/$/,/' | tr '\n' ' ' | sed 's/, $//'; }

# fx_keys <name>: the secret keys it has, each followed by " (empty)" when its value isn't filled in yet
fx_keys() {
  local f k v
  f=$(fx_dir "$1")/secrets.env
  [ -f "$f" ] || return 0
  grep -E '^[A-Z][A-Z0-9_]*=' "$f" | while IFS= read -r k; do
    v=${k#*=} k=${k%%=*}
    [ -n "$v" ] && echo "$k" || echo "$k (empty)"
  done
}

# fx_secret <name>.<KEY>: the value, on stdout with no newline (for a pipe, never for a terminal). One pair of quotes
# around it is dropped. Fails, saying why on stderr, when the fixture, the key or its value is missing.
fx_secret() {
  local n=${1%%.*} k=${1#*.} f v
  fx_name_ok "$n" && [ "$k" != "$1" ] && printf %s "$k" | grep -qE '^[A-Z][A-Z0-9_]*$' \
    || { echo "a secret is <fixture>.<KEY>, e.g. hyrule.PASSWORD: '$1'" >&2; return 2; }
  f=$(fx_dir "$n")/secrets.env
  [ -f "$f" ] || { echo "no fixture $n with secrets on this machine (vmt fixture list)" >&2; return 1; }
  v=$(grep -E "^$k=" "$f" | tail -1)
  [ -n "$v" ] || { echo "fixture $n has no $k (it has: $(fx_keys "$n" | tr '\n' ' '))" >&2; return 1; }
  v=${v#*=}
  case "$v" in \"*\") v=${v#\"} v=${v%\"} ;; \'*\') v=${v#\'} v=${v%\'} ;; esac
  [ -n "$v" ] || { echo "fixture $n's $k is empty: a person fills it in $f" >&2; return 1; }
  printf %s "$v"
}

# fx_list [--product <p>]: each fixture's name and description, as skills are listed, and what decides whether it can
# be used (products, access, url, its secrets' names). --product keeps the ones for that product (or for any).
fx_list() {
  local d n f p="" any="" desc prods
  [ "${1:-}" = --product ] && p=${2:-}
  for d in "$VM_FIXTURES"/*/; do
    d=${d%/} f=$d/fixture.md
    [ -f "$f" ] || continue
    n=$(basename "$d") prods=$(fx_field "$f" products)
    [ -z "$p" ] || [ -z "$prods" ] || echo " $prods " | grep -q " $p " || continue
    any=yes desc=$(fx_field "$f" description)
    case "$desc" in ''|'<'*) desc="(no description yet: fill $f)" ;; esac
    echo "- $n: $desc"
    echo "  products: ${prods:-any}; access: $(fx_field "$f" access | sed 's/ (.*//')$([ -n "$(fx_field "$f" url)" ] \
      && echo "; url: $(fx_field "$f" url)"); secrets: $(fx_secrets_line "$n")"
  done
  [ -n "$any" ] || echo "no fixtures${p:+ for $p} on this machine ($VM_FIXTURES)"
}

fx_show() {
  local d
  fx_name_ok "${1:-}" || { echo "usage: vmt fixture show <name>" >&2; return 2; }
  d=$(fx_dir "$1")
  [ -f "$d/fixture.md" ] || { echo "no fixture $1 on this machine (vmt fixture list)" >&2; return 1; }
  cat "$d/fixture.md"
  echo
  echo "secrets (type one with: app type --secret $1.<KEY>): $(fx_secrets_line "$1")"
  echo "files: $(cd "$d" && ls | grep -vx -e fixture.md -e secrets.env | tr '\n' ' ')"
}

fx_new() {
  local d
  fx_name_ok "${1:-}" || { echo "usage: vmt fixture new <name> (lowercase letters, digits, dashes)" >&2; return 2; }
  d=$(fx_dir "$1")
  [ -e "$d/fixture.md" ] && { echo "$d already exists"; return 0; }
  (umask 077; mkdir -p "$d")
  chmod 700 "$VM_FIXTURES" "$d"
  sed "s/@NAME@/$1/g" "$VMT_DIR/templates/fixture/fixture.md" > "$d/fixture.md"
  (umask 077; cp "$VMT_DIR/templates/fixture/secrets.env" "$d/secrets.env")
  chmod 600 "$d/secrets.env"
  cp "$VMT_DIR/templates/fixture/check.ps1" "$d/check.ps1.example"
  echo "created $d:"
  echo "  fixture.md       its description (what it is, when it applies: all an agent sees in the list) and how to use"
  echo "                   it: agents read it, no secrets"
  echo "  secrets.env      the credentials (KEY=value): a person fills it in, never an agent; never printed"
  echo "  check.ps1.example  rename to check.ps1: vmt apply --fixture $1 then checks it is reachable from the guest"
}
