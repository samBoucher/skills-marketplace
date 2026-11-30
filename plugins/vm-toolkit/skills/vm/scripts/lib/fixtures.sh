# fixtures.sh: test fixtures kept on this machine, never in a repo: a server, a data source or an account a VM can use,
# and its credentials. Sourced by vmt and guest.sh (bash 3.2). They work like skills: an agent reads the list (each one's
# name and description, which says when it applies), then the whole fixture.md of the ones its test needs. One folder
# each, $VM_FIXTURES/<name>/:
#   fixture.md     frontmatter (name, description, url, products, access) and a body (how to use it, what is in it):
#                  agents read it, so never a secret in it
#                  (frontmatter `secrets: USERNAME PASSWORD`: the credentials it needs, by name)
#   check.ps1, apply.ps1, data files (optional): what `vmt apply <vm dir> --fixture <name>` runs in the guest, as any
#                  setup folder (apply.sh); the whole folder is copied there
# Credentials are in the login Keychain (generic passwords, service "vm-toolkit fixture <name>", account <KEY>):
# `vmt fixture secret <name> <KEY>` asks a person for one in a dialog with a hidden field and saves it there. Never
# printed, never in a prompt, a log or an argument list: an agent types one into the guest with
# `app type --secret <name>.<KEY>` without seeing it. A secrets.env in the folder (KEY=value, mode 600) is read when the
# Keychain has no such item: for a machine where a file is wanted, but apply copies it into the guest too.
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

# The Keychain, through security(1) (VM_SECURITY: a fake one for the tests)
fx_kc() { "${VM_SECURITY:-security}" "$@"; }
fx_kc_service() { echo "vm-toolkit fixture $1"; }
fx_kc_has() { fx_kc find-generic-password -s "$(fx_kc_service "$1")" -a "$2" > /dev/null 2>&1; }
fx_kc_get() { fx_kc find-generic-password -s "$(fx_kc_service "$1")" -a "$2" -w 2> /dev/null; }
# fx_kc_set <name> <KEY> <value>: through security's own command reader, so the value is never in an argument list
fx_kc_set() {
  local v
  v=$(printf %s "$3" | sed 's/\\/\\\\/g; s/"/\\"/g')
  printf 'add-generic-password -U -s "%s" -a "%s" -l "%s" -w "%s"\n' "$(fx_kc_service "$1")" "$2" "$(fx_kc_service "$1") $2" "$v" \
    | fx_kc -i > /dev/null 2>&1 && fx_kc_has "$1" "$2"
}

# fx_file_value <name> <KEY>: the value in the fixture's secrets.env, one pair of quotes dropped
fx_file_value() {
  local v
  v=$(grep -E "^$2=" "$(fx_dir "$1")/secrets.env" 2> /dev/null | tail -1)
  v=${v#*=}
  case "$v" in \"*\") v=${v#\"} v=${v%\"} ;; \'*\') v=${v#\'} v=${v%\'} ;; esac
  printf %s "$v"
}

# fx_keys <name>: the credentials it needs (frontmatter secrets, and any in a secrets.env), each with where it is set:
# "USERNAME (Keychain)", "PASSWORD (not set)"
fx_keys() {
  local k
  { fx_field "$(fx_dir "$1")/fixture.md" secrets | tr ' ,' '\n\n'
    grep -oE '^[A-Z][A-Z0-9_]*=' "$(fx_dir "$1")/secrets.env" 2> /dev/null | tr -d =; } \
    | grep -E '^[A-Z][A-Z0-9_]*$' | awk '!seen[$0]++' | while IFS= read -r k; do
      if fx_kc_has "$1" "$k"; then echo "$k (Keychain)"
      elif [ -n "$(fx_file_value "$1" "$k")" ]; then echo "$k (secrets.env)"
      else echo "$k (not set)"; fi
    done
}

# fx_key_ok <name>.<KEY>: sets FX_N and FX_K, or says what a secret looks like
fx_key_ok() {
  FX_N=${1%%.*} FX_K=${1#*.}
  fx_name_ok "$FX_N" && [ "$FX_K" != "$1" ] && printf %s "$FX_K" | grep -qE '^[A-Z][A-Z0-9_]*$' \
    || { echo "a secret is <fixture>.<KEY>, e.g. hyrule.PASSWORD: '$1'" >&2; return 2; }
  [ -f "$(fx_dir "$FX_N")/fixture.md" ] || { echo "no fixture $FX_N on this machine (vmt fixture list)" >&2; return 1; }
}

# fx_secret <name>.<KEY>: the value, on stdout with no newline (for a pipe, never for a terminal): the Keychain's, else
# the secrets.env's. Fails, saying why on stderr, when it is set in neither.
fx_secret() {
  local v
  fx_key_ok "$1" || return
  v=$(fx_kc_get "$FX_N" "$FX_K") || v=""
  [ -n "$v" ] || v=$(fx_file_value "$FX_N" "$FX_K")
  [ -n "$v" ] || { echo "fixture $FX_N's $FX_K is not set: a person runs vmt fixture secret $FX_N $FX_K (it has: $(fx_secrets_line "$FX_N"))" >&2; return 1; }
  printf %s "$v"
}

# fx_set_secret <name> <KEY> [--stdin | --rm]: saves a credential in the login Keychain, asking for it in a dialog
# (a hidden field, but for a user name), or reading it from stdin; --rm deletes it. Prints its name, never its value.
fx_set_secret() {
  local v hidden="with hidden answer"
  local rc
  fx_key_ok "${1:-}.${2:-}"; rc=$?
  [ $rc = 2 ] && echo "usage: vmt fixture secret <name> <KEY> [--stdin | --rm]" >&2
  [ $rc = 0 ] || return $rc
  case "${3:-}" in
    --rm) fx_kc delete-generic-password -s "$(fx_kc_service "$FX_N")" -a "$FX_K" > /dev/null 2>&1 \
            && echo "deleted $FX_N.$FX_K from the Keychain" || { echo "no $FX_N.$FX_K in the Keychain" >&2; return 1; }
          return ;;
    --stdin) v=$(cat) ;;
    '') case "$FX_K" in USER|USERNAME|LOGIN|EMAIL|DOMAIN) hidden="" ;; esac
        v=$("${VM_OSASCRIPT:-osascript}" -e "text returned of (display dialog \"$FX_K for the test fixture $FX_N (saved in your login Keychain):\" default answer \"\" $hidden with title \"vm-toolkit\" buttons {\"Cancel\", \"Save\"} default button \"Save\")" 2> /dev/null) \
          || { echo "cancelled: nothing saved" >&2; return 1; } ;;
    *) echo "usage: vmt fixture secret <name> <KEY> [--stdin | --rm]" >&2; return 2 ;;
  esac
  [ -n "$v" ] || { echo "empty: nothing saved" >&2; return 1; }
  fx_kc_set "$FX_N" "$FX_K" "$v" || { echo "could not save $FX_N.$FX_K in the Keychain (locked?)" >&2; return 1; }
  echo "saved $FX_N.$FX_K in the login Keychain"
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
  echo "secrets (type one with: app type --secret $1.<KEY>; set one: vmt fixture secret $1 <KEY>): $(fx_secrets_line "$1")"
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
  cp "$VMT_DIR/templates/fixture/check.ps1" "$d/check.ps1.example"
  echo "created $d:"
  echo "  fixture.md       its description (what it is, when it applies: all an agent sees in the list) and how to use"
  echo "                   it: agents read it, no secrets"
  echo "  credentials      name them in fixture.md (secrets: USERNAME PASSWORD), then a person saves each in the"
  echo "                   Keychain: vmt fixture secret $1 <KEY> (a dialog; never printed)"
  echo "  check.ps1.example  rename to check.ps1: vmt apply --fixture $1 then checks it is reachable from the guest"
}
