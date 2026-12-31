---
name: grocerlysri-commit-bug
description: >-
  Safely reviews, stages, and commits changes for a specific bug ID from
  docs/bugs.md using a focused conventional commit message. Use when asked to
  commit a bug fix in GrocerlySri.
---

# GrocerlySri Commit Bug

Safely commit the changes belonging to a specific bug fix (e.g., `BUG-001`) without pulling in unrelated edits, secrets, or build artifacts.

## Trigger & Scope

- Activate when asked to commit changes for a bug ID (e.g., `BUG-001`) from `docs/bugs.md`.
- **Never push** to a remote unless the user explicitly asks.
- **Never run `git add -A` or `git add .` blindly.** Stage only the exact files belonging to the bug fix (plus `docs/bugs.md` if updated).
- Never commit secrets, keys, `.env` files, `.dart_tool/`, `build/`, or `.DS_Store`.

## Procedure

### 1. Inspect Working Tree & Diff

Run read-only git checks from the repository root (`grocerlysri/`):

```sh
git status -s
git diff
git diff --cached
```

1. Identify which changed/untracked files belong to the requested bug ID.
2. Flag any unrelated modified or untracked files and leave them **unstaged** (ask the user if ownership is ambiguous).

### 2. Safety & Consistency Checks

1. **Secret scan on the diff:** Check changed lines for hardcoded Supabase URLs, anon/publishable keys, service-role keys, or `GEMINI_API_KEY` values (`supabase.co`, `eyJ...`, `sb_publishable_`, `sb_secret_`, `AIza...`). Stop immediately and warn if any secret appears.
2. **Bug tracker check:** Verify the bug ID exists in `docs/bugs.md` and reflects the fix (`fixed` or `verified`). If it is still marked `open`/`in-progress`, ask or update its status and summary note before committing.
3. **Verification check:** Confirm the relevant static check passed for the touched files (e.g., `flutter analyze` for Dart edits, `deno check` for Edge Function edits if available). If not yet run in the current state, run it or report why it couldn't run.

### 3. Stage Only Bug Files

Stage only the files tied to this bug (and `docs/bugs.md` if updated):

```sh
git add <file1> <file2> docs/bugs.md
```

Verify the staged set with:

```sh
git diff --cached --stat
```

### 4. Commit

Create a single conventional commit referencing the bug ID, matching the touched component:

- `fix(parse-receipt): <short summary> (BUG-001)`
- `fix(upload): <short summary> (BUG-004)`
- `fix(auth): <short summary> (BUG-010)`
- `fix(schema): <short summary> (BUG-007)`
- `test(app): <short summary> (BUG-012)`
- `chore(repo): <short summary> (BUG-013)`

Example:

```sh
git commit -m "fix(parse-receipt): validate storage_path ownership (BUG-001)"
```

Do **not** push or amend unless explicitly requested.

### 5. Confirm Result

Run:

```sh
git log -1 --oneline
git status -s
```

Report the commit SHA, commit message, committed files, and any remaining unstaged/untracked files.
