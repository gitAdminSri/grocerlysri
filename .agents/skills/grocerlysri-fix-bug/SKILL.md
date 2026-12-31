---
name: grocerlysri-fix-bug
description: >-
  Plans and implements a specific bug from docs/bugs.md in the GrocerlySri
  repository, runs targeted verification, and updates the bug status. Use when
  asked to plan, fix, or implement a bug ID (e.g. BUG-001) from docs/bugs.md.
---

# GrocerlySri Fix Bug

Plan and implement a single, tightly scoped bug from `docs/bugs.md` without modifying unrelated code or auto-committing.

## Trigger & Scope

- Activate when the user asks to plan, fix, or implement a specific bug (e.g., `BUG-001`) listed in `docs/bugs.md`.
- Keep edits strictly scoped to the specified bug and its tracker entry in `docs/bugs.md`.
- **Do not commit or push** automatically; leave committing to `grocerlysri-commit-bug`.
- Respect project conventions in `AGENTS.md` and `.agents/rules/flutter-supabase.md`:
  - Match the `file_picker` API locked in `grocerlysri/pubspec.lock` (do not assume `FilePicker.platform` exists).
  - Never hardcode Supabase URLs, anon/publishable keys, service-role keys, or `GEMINI_API_KEY`.
  - Keep receipt uploads scoped to `<auth.uid()>/...` in the private `grocerlysri-receipts` bucket.
  - Preserve `receipts` → `receipt_items` and `canonical_products` + `product_aliases` → `price_observations` (`latest_store_prices`) contracts.

## Procedure

### 1. Load Bug & Context

1. Read the requested bug entry (by ID, e.g., `BUG-001`) in `docs/bugs.md`.
2. Read the exact file(s) listed in **File / Location** and any directly related callers or schema definitions.
3. Read `AGENTS.md` and `.agents/rules/flutter-supabase.md` if not already in context.
4. Check if the bug is already `fixed`, `verified`, or `wontfix`; if so, confirm with the user before making changes.

### 2. Draft & Confirm Plan

Before editing, present a brief plan containing:

- **Bug ID & Title**
- **Files to change** (and confirm any new migration file if SQL is required — avoid rewriting already-applied migrations unless explicitly requested)
- **Minimal fix approach** and key edge cases
- **Verification commands** to run after editing

Pause for user approval before editing if the fix:
- Changes SQL schema, constraints, views, or RLS policies
- Changes authentication flows
- Involves ambiguity between multiple valid designs

Otherwise, proceed directly to implementation (unless the user explicitly asked for a plan only).

### 3. Implement

1. Mark the bug as `in-progress` in `docs/bugs.md` (summary table and detail section) if the fix spans multiple steps.
2. Apply the minimal change needed to resolve the bug cleanly, matching repository style and formatting.
3. Do not refactor unrelated functions, touch other bug IDs, or alter unrelated files.

### 4. Verify

Run the verification relevant to what changed:

- **Dart / Flutter changes (`grocerlysri/`):**
  - Run `flutter analyze` from `grocerlysri/`.
  - Run `flutter test` if test files were touched or relevant tests exist.
- **Edge Function changes (`supabase/functions/`):**
  - Run `deno check <file>` and `deno lint <file>` if `deno` is installed; otherwise note clearly that Deno wasn't available to run locally.
- **SQL / Migration changes (`supabase/migrations/`):**
  - Cross-check table, column, index, view, and RLS policy alignment against `supabase/functions/parse-receipt/index.ts` and Dart code.

Fix any issues introduced by the edit before finishing.

### 5. Update `docs/bugs.md`

Update the specified bug entry in both the **Summary** table and **Details** section:

- Set **Status** to `fixed` (or `verified` only if verified end-to-end at runtime, not just statically).
- Record a concise summary of what changed and the exact verification result under **Notes / Commit** (leaving commit SHA blank until `grocerlysri-commit-bug` runs).

## Output Format

Reply concisely with:

1. **Bug & Files Changed** (clickable `file://` links)
2. **Summary of Fix** (2–4 bullets)
3. **Verification Results** (exact commands and pass/fail output)
4. **Tracker Status** (updated status in `docs/bugs.md`)
5. Reminder that changes are uncommitted and ready for `grocerlysri-commit-bug` when approved.
