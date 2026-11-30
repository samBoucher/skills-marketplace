---
name: backport
description: "[EXPERIMENTAL] Backports merged commits or PRs from master to one or more release branches: each one cherry-picked on its own (-x, so it stays tied to its ticket) in a throwaway worktree, dry-run first, conflicts explained (most come from master-only neighbours, not from a dependency), built and tested, pushed once the user says so, then the Jira fix version moved to the release's next unreleased version. Takes the commits/PRs and the versions (2027.1, release/2027.1…), and asks for whichever is missing. Also answers 'which of my commits aren't on 2027.1 yet?'. Use for 'backport #24914 to 2027.1', 'cherry-pick these PRs into 2026.4 and 2027.1', 'any new commits to backport?', 'check again'."
---

# Backport to release branches

`S=<skill dir>/scripts`, where `<skill dir>` is this skill's base directory. Run the scripts from inside the repo, or
pass `--repo <path>`. Both fetch `origin` first, and work only on `origin/<branch>`: the user's checkout and its
uncommitted changes are never touched. zsh does not word-split an unquoted variable: loop with `while read`, or pass
the arguments literally.

## Rules

- **Nothing outward without a yes.** A push and a Jira edit each need the user's explicit go-ahead in this turn, for
  this list of commits. "Check", "any new commits?" or "list them" is not one: list, dry-run, then ask. One yes to a
  plan you showed (these commits, these branches, these fix versions) covers that plan, and nothing added after it.
- **One commit per pick.** Never squash several into one commit or one PR: each backport stays tied to its own ticket.
  Pick oldest first (the script orders them), since a later commit can build on an earlier one.
- **Push before Jira.** Edit a fix version only once its push succeeded, so Jira never names a release that lacks the fix.
- Never print or commit a credential file.

## 1. Inputs

The skill needs **what** to backport and **where**:

- **What:** commits (any sha on master) or PRs (`#24914`, `24914`, a PR URL: its number). A PR must be merged: its merge
  commit on master is what gets picked (`pick.sh` says `unmerged` otherwise).
- **Where:** one or more versions. `2027.1` means `release/2027.1`; a full branch name is taken as is. Check each exists:
  `git ls-remote --heads origin 'release/*'`.

If either is missing, ask with AskUserQuestion before anything else: for the versions, offer the newest release
branches (multi-select); for the commits, offer the user's unbackported ones from step 2 (multi-select).

## 2. "What haven't I backported?"

Only when the user asks for it (or to offer commits in step 1):

```
$S/missing.sh [--author '<regex>'] release/2027.1
```

It lists the author's master commits since the branch was cut (the merge base), oldest first, tab-separated: status,
sha, date, ticket, PR, subject. `missing` is not on the branch; `picked:<sha>` is, by a `-x` trailer; `same` is an equal
patch without one (merged by hand, or its change rode in with another pick). The author defaults to the repo's git
user name or email; when the user commits under several (`Fortin|xfortin`), pass `--author`. Show the `missing` ones
as a table (ticket, PR, subject, date), and mention open PRs that will need it later:
`gh pr list --state open --author @me --base master`.

## 3. Dry-run, then ask

```
$S/pick.sh --dry-run release/2027.1 '#24914' 7ee9f89614b5
```

It picks every commit in a throwaway worktree, aborts conflicts and goes on, removes the worktree, and prints one line
per commit: `picked`, `already` (on the branch: don't pick again), `empty` (its changes reached the branch another way:
nothing to push for it), `conflict` (files, and the master commits since the cut that touched each), `unmerged`.
Run it for each target branch.

Then show the user, per branch: what applies cleanly, what is already there, what conflicts and why (see Conflicts), and
the fix version each ticket will get (step 6). Ask: go ahead with the picks, the push and the fix versions?

### Conflicts

Most backport conflicts are not dependencies. The release branch was cut recently, but master moved on around the same
lines: a master-only feature added a method next to the one the fix touches, or a CI job reordered the file
("Sorted C# files"), so the fix's context lines don't match. `pick.sh` names the master commits
that touched each conflicted file since the cut. Read them before calling it a dependency:

- **Adjacent context** (the usual case): resolve by keeping only the commit's own change; drop every line the
  master-only commits brought. Check: `git diff origin/master -- <file>` in the worktree must differ from master only by
  those master-only features, nothing of the fix.
- **Real dependency** (the fix calls something only master has): say which commit it needs, and ask whether to backport
  that one first, or to stop.

Tell the user which it is, with the commits, before resolving. Never call it a dependency without having read them.

## 4. Pick, build, test

With the go-ahead, per branch:

```
$S/pick.sh release/2027.1 <the same commits>
```

It leaves the worktree (`<repo>-backport-release-2027.1`, beside the repo) with the picks applied, or stops mid-pick at
a conflict: resolve it there, `git -C <wt> add <files>`, `git -C <wt> cherry-pick --continue`, then run the same
`pick.sh` again: it reuses the worktree, and the commits already in it come out `already`.

Then build the narrowest projects that cover the touched files, and run their tests, **in the worktree**: the repo's own
notes say how (its `CLAUDE.md`, and `references/<project>.md` here, e.g. [devolutions-rdm.md](references/devolutions-rdm.md)).
Long builds go to the background. A red build or test stops the push: report it with its output.

## 5. Push

```
git -C <wt> push origin HEAD:release/2027.1
```

If it is rejected because the branch moved: `git -C <wt> fetch origin release/2027.1`,
`git -C <wt> rebase origin/release/2027.1`, look at what landed (`git log --stat` of the new commits: does any touch
the same files?), rebuild if one does, push again. Never force-push a release branch.

Then remove the worktree: `git worktree remove --force <wt>` and `git worktree prune`.

## 6. Jira fix versions

For each ticket in the pushed subjects (a PR with no ticket in its title: skip it, and say so):

1. Read it: `getJiraIssue` with `fields: ["fixVersions"]`.
2. Find the project's versions: `executeRead` `getJiraProjectVersions` (find the name with `discover` the first time).
   The target is the **earliest unreleased** version of the release line (`2027.1.*` for `release/2027.1`), per project:
   DVLS and RDMW versions differ.
3. The new list: the ticket's versions, minus the one of the line master ships next (e.g. `2027.2.0.0`, which the ticket
   got when it merged), plus the target. Backported to several lines: one target per line. A ticket with no fix version
   at all (a backlog item, a demo) is left alone unless the user says otherwise.
4. Set it (`editJiraIssue`, `fields: {"fixVersions": [{"id": "<id>"}, …]}`), then read it back and confirm.

## 7. Report

Per branch: each commit, as `release sha ← master sha`, its ticket and PR. Then the builds and the test counts, any
conflict and how it was resolved, the fix versions as read back, and that the worktree is removed. Last, what is left:
commits still `missing` (if step 2 ran) and open PRs.
