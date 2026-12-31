---
name: grocerlysri-audit
description: >-
  Audits the current status of the GrocerlySri project, checks Flutter/Supabase
  readiness, identifies bugs and security/schema risks, syncs findings into
  docs/bugs.md, and proposes prioritized enhancements. Use when asked to review
  project status, audit bugs, check readiness, or suggest enhancements for
  GrocerlySri.
---

# GrocerlySri Audit

Perform a structured, read-only audit of the GrocerlySri repository covering the Flutter Web client, Supabase schema/RLS migrations, Edge Functions, and project conventions.

## Trigger & Scope

- Activate when asked to review project status, audit bugs, check readiness, or suggest enhancements for GrocerlySri.
- **Default to read-only inspection for code and infrastructure.** Do not modify source files, `pubspec.*`, `AGENTS.md`, migrations, Edge Functions, or RLS policies unless the user explicitly asks to apply fixes.
- **Sync identified bugs into `docs/bugs.md`.** After completing the audit, add any newly discovered bugs/risks to `docs/bugs.md` (creating it if missing) so they can be reviewed and fixed with `grocerlysri-fix-bug` and committed with `grocerlysri-commit-bug`.
- Note the nested Flutter package layout: the repo root contains `AGENTS.md`, `.agents/`, and `supabase/`, while the Flutter app lives in `grocerlysri/` (with `grocerlysri/lib/`, `grocerlysri/pubspec.yaml`, `grocerlysri/pubspec.lock`, and `grocerlysri/test/`).

## Procedure

### 1. Status Review

Inspect the following paths (read-only):

- `grocerlysri/lib/` (and check for stray files in repo-root `lib/`)
- `grocerlysri/pubspec.yaml` and `grocerlysri/pubspec.lock`
- `grocerlysri/test/`
- `AGENTS.md` and `.agents/rules/`
- `supabase/migrations/`
- `supabase/functions/parse-receipt/`

Evaluate each core area as **Implemented**, **Partially wired**, **Stubbed**, or **Missing**:

1. **Auth** (sign-in, sign-up, sign-out, session listener, `--dart-define` initialization)
2. **Receipt upload** (`file_picker` selection, Web-safe `Uint8List` upload to private bucket `grocerlysri-receipts` under `<user.id>/<timestamp>_<filename>`)
3. **`parse-receipt` Edge Function** (invocation from Flutter, auth verification, Storage download, Gemini structured JSON parsing, DB persistence)
4. **Alias mapping** (`canonical_products` and `product_aliases` resolution and fallback handling)
5. **Price comparisons** (`price_observations` writes and `latest_store_prices` view queries/UI)

Run static analysis from the Flutter app root (`grocerlysri/`):

```sh
flutter analyze
```

Record whether `flutter analyze` **passes** or **fails**, including any errors, warnings, or infos. (If sandbox permissions block Flutter cache writes, report that clearly before requesting approval or noting the check was blocked.)

### 2. Bug & Risk Audit

Check every item below and record exact file paths and line numbers for findings:

- **Compile & analysis issues:** Any errors/warnings from `flutter analyze`, outdated imports, broken widget tests (e.g. `grocerlysri/test/widget_test.dart`), or stray duplicate files outside `grocerlysri/lib/`.
- **`file_picker` API alignment:** Compare calls in `grocerlysri/lib/screens/receipt_upload_screen.dart` against the exact version locked in `grocerlysri/pubspec.lock`. Flag any assumption that `FilePicker.platform` exists on `file_picker` v13+ and verify Web `Uint8List` compatibility (`readAsBytes()` vs `bytes`).
- **Auth, session & config gaps:** Check `--dart-define` handling (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`) for missing/empty value guards, `mounted` checks after `await` before `setState`, unauthenticated upload guards, and session/error surfacing.
- **CORS & Edge Function handling:** Inspect `supabase/functions/parse-receipt/index.ts` for `OPTIONS` preflight handling, `Access-Control-Allow-Origin`/`Headers`/`Methods`, error responses preserving CORS headers, and JWT/user authorization checks.
- **Storage path & RLS alignment:** Verify client upload paths match `<user_id>/...` in the private `grocerlysri-receipts` bucket and align with `storage.objects` policies (`auth.uid()`) and bucket configuration in `supabase/migrations/`.
- **Schema, column & view alignment:** Cross-check table/column names, types, nullability, foreign keys, indexes, and view definitions across SQL migrations, `parse-receipt`, and Dart code for:
  - `stores`
  - `canonical_products`
  - `product_aliases`
  - `receipts`
  - `receipt_items`
  - `price_observations`
  - `latest_store_prices`
- **Hardcoded secrets & keys:** Search client code, Edge Functions, and config files (excluding `.dart_tool/` and `build/`) for hardcoded Supabase URLs, anon/publishable keys, service-role keys, or `GEMINI_API_KEY` values. Confirm Dart uses `--dart-define` and Edge Functions use `Deno.env`.

### 3. Sync Bugs into `docs/bugs.md`

Update `docs/bugs.md` (create it using the same Summary table + Details layout if missing):

1. Read existing entries in `docs/bugs.md` first to avoid duplicates (match by file/location and underlying issue).
2. Assign sequential IDs (`BUG-NNN`, continuing from the highest existing ID) for each **new** bug/risk discovered.
3. Add each new bug to both the **Summary** table and the **Details** section with `Status: open`, `Severity`, `Area`, `File / Location`, `Issue`, `Proposed Fix`, `Verification`, and `Notes / Commit`.
4. **Never overwrite** an existing bug's `in-progress`, `fixed`, `verified`, or `wontfix` status or commit notes. If a previously `fixed`/`verified` bug appears to have regressed, flag it in the audit output and add a note rather than silently resetting it.

### 4. Prioritized Enhancements

Group actionable recommendations into three tiers:

1. **Quick wins (Flutter Web MVP):** Small, high-impact fixes to complete the end-to-end upload → parse → display loop on Chrome.
2. **Medium-term reliability:** Unit/widget/Edge Function tests, receipt upload/parse idempotency (e.g., deduplication keys/hashes, status transitions), error recovery, and price comparison views/queries.
3. **Future expansion (iOS/Android):** Mobile permissions, camera/gallery capture, large-file handling, deep linking, and platform packaging.

## Output Format

Return the audit report in this exact four-section structure:

1. **Status Summary** — Markdown table with columns: `Area | Status | Evidence / Files | Notes` (including a dedicated row for `flutter analyze`).
2. **Bugs & Risks** — Ordered highest to lowest severity using a table or concise list containing:
   - **ID** (`BUG-NNN` matching `docs/bugs.md`)
   - **Severity** (`Critical` / `High` / `Medium` / `Low`)
   - **File / Location** (path and line range)
   - **Issue** (concrete mismatch, gap, or risk)
   - **Fix** (minimal recommended change)
   - Also briefly note which bug IDs were **added**, **already tracked**, or **possible regressions** in `docs/bugs.md`.
3. **Prioritized Enhancements** — Three subsections matching:
   - Quick wins (Flutter Web MVP)
   - Medium-term reliability (tests, idempotency, comparison views)
   - Future expansion (iOS/Android)
4. **Next 3 Actions** — Exactly 3 concrete, ordered, copy-pasteable or file-specific next steps to execute immediately.
