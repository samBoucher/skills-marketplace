# Devolutions/RDM

## Branches

`release/<year>.<n>` (e.g. `release/2027.1`), cut from `master`. Commits are squash-merged PRs, subject
`[TICKET-123] <past tense verb> … (#24914)`, so a PR is one commit.

## Conflicts

The `[CI] Sorted C# files` and `[CI][DVLS] Sorted C# files and regenerated models` commits on master reorder members
alphabetically: a fix's new method then lands next to a master-only one, and the pick conflicts on context only.
`git log --oneline <cut>..origin/master -- <file>` shows them with the features they moved.

## Build and test in the worktree

Always `-c Debug`, the narrowest project that covers the change (`CLAUDE.md`, `docs/processes/LOCAL_BUILDS.md`).
From the worktree root, in the background:

- **DVLS Console, common logic** (`DVLS/Console/Console.Common/…`):
  `dotnet build DVLS/Console/Console.Common.Tests/DPS.Console.Common.Tests.csproj -c Debug /p:PlatformTargetFramework=net10.0`,
  then `dotnet test … --no-build --filter "FullyQualifiedName~<Area>"`.
- **Console UI** (`Console/…`): `dotnet build Console/Console.Shared.Tests/Console.Shared.Tests.csproj -c Debug`, then
  `dotnet test … --no-build --filter …`.
- **RDM, Avalonia controls and views** (`RDM/Shared/…`, `Design/Avalonia/…`): the test project next to the change
  (`Windows/RemoteDesktopManager/Core.Tests/`, or the module's own); the Windows-only projects don't build on a Mac,
  say so rather than skip silently.

Tests that need a real SQL Server or PostgreSQL don't run locally: say which were not exercised.

## Jira

Site `devolutions.atlassian.net`. DVLS and RDMW have their own versions (`2027.1.3.0` in DVLS is not RDMW's). A merged
ticket gets master's next line (`2027.2.0.0`); a backport replaces it with the release line's earliest unreleased
version. DEVEX tickets often have no fix version (backlog): leave them.
