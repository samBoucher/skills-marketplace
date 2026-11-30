#!/bin/bash
# pick.sh [--repo <path>] [--source <branch>] [--dry-run] <release branch> <commit or PR>...: cherry-picks (-x) the
# commits onto the release branch, oldest first, in a detached worktree beside the repo (<repo>-backport-<branch>), so
# the user's checkout is never touched. A PR is "#123" or "123": its merge commit on the source branch (gh).
# One tab-separated line per commit: result, source sha, release sha or detail, subject. Result is
#   picked     applied cleanly (release sha follows)
#   already    on the release branch already, by a -x trailer or an equal patch: not picked again
#   empty      applied to nothing: the release branch has its changes another way (skipped)
#   conflict   files in conflict, and the source-branch commits since the cut that touched them (most often why)
#   unmerged   the PR is not merged into the source branch yet
# Without --dry-run: stops at the first conflict, with the worktree left mid-pick for resolution; the worktree stays
# either way, for the build, the tests and the push. Run again with the same commits once the conflict is resolved and
# continued: it reuses the worktree, and what is already in it comes out "already". With --dry-run: aborts each conflict
# and goes on, then removes the worktree. Never pushes.
set -euo pipefail

repo=. source=master dry=no
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo=$2; shift 2 ;;
    --source) source=$2; shift 2 ;;
    --dry-run) dry=yes; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[ $# -ge 2 ] || { echo "usage: pick.sh [--repo <path>] [--source <branch>] [--dry-run] <release branch> <commit or PR>..." >&2; exit 2; }
release=$1; shift
repo=$(git -C "$repo" rev-parse --show-toplevel)
g() { git -C "$repo" "$@"; }

for attempt in 1 2 3; do
  if g fetch -q origin "$source" "$release" 2>/dev/null; then break; fi
  [ "$attempt" = 3 ] && { echo "fetch of origin/$source and origin/$release failed" >&2; exit 1; }
  sleep 2
done
base=$(g merge-base "origin/$release" "origin/$source")

# Resolve to full shas, dated, so they apply oldest first whatever order they were given in.
resolved=""
for ref in "$@"; do
  if printf '%s' "$ref" | grep -qE '^#?[0-9]{1,6}$'; then
    n=${ref#\#}
    oid=$(cd "$repo" && gh pr view "$n" --json state,mergeCommit,baseRefName \
      -q 'if .state == "MERGED" then .mergeCommit.oid else "" end')
    if [ -z "$oid" ]; then
      printf 'unmerged\t#%s\t-\t%s\n' "$n" "$(cd "$repo" && gh pr view "$n" --json title -q .title 2>/dev/null || echo '?')"
      continue
    fi
    sha=$oid
  else
    sha=$(g rev-parse --verify -q "$ref^{commit}") || { echo "unknown commit: $ref" >&2; exit 2; }
  fi
  g merge-base --is-ancestor "$sha" "origin/$source" || { echo "$ref is not on origin/$source" >&2; exit 2; }
  resolved="$resolved$(g log -1 --format='%ct %H' "$sha")"$'\n'
done
shas=$(printf '%s' "$resolved" | sort -n | awk 'NF { print $2 }' | awk '!seen[$0]++')
[ -n "$shas" ] || exit 0

slug=$(printf '%s' "$release" | tr '/' '-')
wt="$(dirname "$repo")/$(basename "$repo")-backport-$slug"
[ "$dry" = yes ] && wt="$wt-dry"
w() { git -C "$wt" "$@"; }
if [ -e "$wt" ]; then
  if [ "$dry" = yes ]; then
    echo "worktree $wt exists: remove it first (git worktree remove --force $wt; git worktree prune)" >&2
    exit 1
  fi
  if w rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null; then
    echo "$wt is mid-pick: resolve, git -C $wt add <files>, git -C $wt cherry-pick --continue, then run again" >&2
    exit 1
  fi
  echo "# reusing worktree: $wt  (at $(w rev-parse --short=12 HEAD))" >&2
else
  g worktree add -q --detach "$wt" "origin/$release"
  echo "# worktree: $wt  (origin/$release at $(w rev-parse --short=12 HEAD), cut $(g rev-parse --short=12 "$base"))" >&2
fi

picks=$(w log --format=%B "$base..HEAD" | sed -n 's/.*cherry picked from commit \([0-9a-f]\{7,40\}\).*/\1/p')

stopped=no
for sha in $shas; do
  subject=$(g log -1 --format=%s "$sha")
  short=${sha:0:12}
  if printf '%s\n' "$picks" | awk -v s="$sha" 'length($0) && index(s, $0) == 1 { f = 1 } END { exit !f }' \
     || [ "$(w cherry HEAD "$sha" "$sha^" | cut -c1)" = "-" ]; then
    printf 'already\t%s\t-\t%s\n' "$short" "$subject"
    continue
  fi
  mainline=""
  [ "$(g rev-list --parents -n1 "$sha" | wc -w)" -gt 2 ] && mainline="-m 1"
  # shellcheck disable=SC2086
  if w cherry-pick -x $mainline "$sha" >/dev/null 2>&1; then
    printf 'picked\t%s\t%s\t%s\n' "$short" "$(w rev-parse --short=12 HEAD)" "$subject"
    continue
  fi
  conflicted=$(w diff --name-only --diff-filter=U)
  if [ -z "$conflicted" ] && [ -z "$(w status --porcelain --untracked-files=no)" ]; then
    w cherry-pick --skip >/dev/null 2>&1 || true
    printf 'empty\t%s\t-\t%s\n' "$short" "$subject"
    continue
  fi
  detail=""
  for f in $conflicted; do
    others=$(g log --format='%h %s' "$base..origin/$source" -- "$f" | grep -v "^${sha:0:7}" | head -5 | paste -sd ';' -)
    detail="$detail$f <- ${others:-nothing on $source since the cut}; "
  done
  printf 'conflict\t%s\t%s\t%s\n' "$short" "$detail" "$subject"
  if [ "$dry" = yes ]; then
    w cherry-pick --abort
  else
    stopped=yes
    break
  fi
done

if [ "$dry" = yes ]; then
  g worktree remove --force "$wt"
  g worktree prune
elif [ "$stopped" = yes ]; then
  echo "# stopped at a conflict; resolve in $wt, then: git -C $wt cherry-pick --continue" >&2
else
  echo "# ready in $wt: build, test, then push with: git -C $wt push origin HEAD:$release" >&2
fi
