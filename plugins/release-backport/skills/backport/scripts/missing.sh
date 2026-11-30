#!/bin/bash
# missing.sh [--repo <path>] [--author <regex>] [--source <branch>] <release branch>: the author's commits on the source
# branch (master) since the release branch was cut, oldest first, and whether each one reached the release branch.
# One tab-separated line per commit: status, sha, date, ticket, PR, subject. Status is
#   missing   not on the release branch
#   picked    a release commit says "cherry picked from commit <sha>" (the release sha follows the status, "picked:<sha>")
#   same      an equal patch is on the release branch without that trailer (merged by hand, or the same PR twice)
# The author defaults to this repo's git user.name or user.email (an extended regex, git log --author).
set -euo pipefail

repo=. author="" source=master
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo=$2; shift 2 ;;
    --author) author=$2; shift 2 ;;
    --source) source=$2; shift 2 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[ $# -eq 1 ] || { echo "usage: missing.sh [--repo <path>] [--author <regex>] [--source <branch>] <release branch>" >&2; exit 2; }
release=$1
g() { git -C "$repo" "$@"; }

if [ -z "$author" ]; then
  author="$(g config user.name)|$(g config user.email)"
fi

# Another git process (an IDE, a background fetch) can hold the ref lock for a moment: retry.
for attempt in 1 2 3; do
  if g fetch -q origin "$source" "$release" 2>/dev/null; then break; fi
  [ "$attempt" = 3 ] && { echo "fetch of origin/$source and origin/$release failed" >&2; exit 1; }
  sleep 2
done

base=$(g merge-base "origin/$release" "origin/$source")
echo "# cut: $(g log -1 --format='%h %cd' --date=format:'%Y-%m-%d %H:%M' "$base")  release: origin/$release  source: origin/$source" >&2

mine=$(g log -E --author="$author" --format=%H "$base..origin/$source")
[ -n "$mine" ] || exit 0

# release sha + the source sha its -x trailer names
picks=$(g log --format='%H%x09%B' "$base..origin/$release" \
  | perl -ne 'if (/^([0-9a-f]{40})\t/) { $c = $1 } if (/cherry picked from commit ([0-9a-f]{7,40})/) { print "$c\t$1\n" }')

g cherry "origin/$release" "origin/$source" "$base" | while read -r mark sha; do
  printf '%s\n' "$mine" | grep -qx "$sha" || continue
  status=missing
  hit=$(printf '%s\n' "$picks" | awk -F'\t' -v s="$sha" 'length($2) && index(s, $2) == 1 { print substr($1, 1, 12); exit }')
  if [ -n "$hit" ]; then
    status="picked:$hit"
  elif [ "$mark" = "-" ]; then
    status=same
  fi
  subject=$(g log -1 --format=%s "$sha")
  ticket=$(printf '%s' "$subject" | grep -oE '[A-Z][A-Z0-9]+-[0-9]+' | head -1 || true)
  pr=$(printf '%s' "$subject" | grep -oE '\(#[0-9]+\)' | tail -1 | tr -d '()' || true)
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$status" "${sha:0:12}" "$(g log -1 --format=%cd --date=short "$sha")" \
    "${ticket:--}" "${pr:--}" "$subject"
done
