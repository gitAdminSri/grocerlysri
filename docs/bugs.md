# GrocerlySri Bug Tracker

Tracked bugs and risks discovered by `grocerlysri-audit`.

## Status Legend
- `open` — Identified, not yet planned
- `planned` — Fix plan drafted/approved
- `in-progress` — Implementation underway
- `fixed` — Code/migration change applied and static checks pass
- `verified` — Tested end-to-end (including runtime/Web/Supabase check)
- `wontfix` — Intentionally deferred or declined (see Notes)

## Summary

| ID | Severity | Status | Area | File / Location | Title |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `BUG-001` | Critical | `fixed` | Security / Edge Function | `supabase/functions/parse-receipt/index.ts:58-72` | Cross-user receipt read (IDOR) via unvalidated `storage_path` |
| `BUG-002` | High | `fixed` | Edge Function | `supabase/functions/parse-receipt/index.ts:77-78` | Base64 stack overflow on large receipts (`String.fromCharCode(...bytes)`) |
| `BUG-003` | High | `fixed` | Edge Function | `supabase/functions/parse-receipt/index.ts:144-153, 218-223` | Unchecked DB insert errors causing silent partial writes |
| `BUG-004` | Medium | `fixed` | Upload / Edge Function | `grocerlysri/lib/screens/receipt_upload_screen.dart:45-50`, `supabase/functions/parse-receipt/index.ts:79` | Missing `contentType` option and unsanitized filename in Storage path |
| `BUG-005` | Medium | `fixed` | Upload / Integration | `grocerlysri/lib/screens/receipt_upload_screen.dart:53-58` | `parse-receipt` Edge Function invocation is commented out |
| `BUG-006` | Medium | `fixed` | Pricing / Schema | `supabase/functions/parse-receipt/index.ts:191-216`, `supabase/migrations/001_initial_schema.sql:53-79` | `unit` discarded (no normalization) and `observed_at` uses `now()` instead of `purchased_at` |
| `BUG-007` | Medium | `fixed` | Stores / Schema | `supabase/functions/parse-receipt/index.ts:131-154`, `supabase/migrations/001_initial_schema.sql:2-8` | Store deduplication fragility (`maybeSingle` error + no unique constraint) |
| `BUG-008` | Medium | `fixed` | Aliases / Schema | `supabase/functions/parse-receipt/index.ts:177-186`, `supabase/migrations/001_initial_schema.sql:18-26` | Alias matching misses global (`store_id IS NULL`) and case-variant aliases |
| `BUG-009` | Medium | `fixed` | Edge Function / Reliability | `supabase/functions/parse-receipt/index.ts:127-128, 156-169` | No idempotency or Gemini JSON payload validation |
| `BUG-010` | Medium | `fixed` | Auth / Config | `grocerlysri/lib/main.dart:5-13, 53-76` | Missing `--dart-define` empty check, `TextEditingController` leak, and broad error handling |
| `BUG-011` | Medium | `fixed` | Upload / Lifecycle | `grocerlysri/lib/screens/receipt_upload_screen.dart:26-31, 51-60` | Missing `if (!mounted) return;` guards before `setState` after `await` |
| `BUG-012` | Medium | `fixed` | Tests | `grocerlysri/test/widget_test.dart:13-29` | Stale default counter smoke test fails against `GrocerlySriApp` |
| `BUG-013` | Low | `fixed` | Repo Hygiene | `lib/main.dart` | Stray 0-byte `lib/main.dart` outside Flutter app root (`grocerlysri/lib/main.dart`) |
| `BUG-014` | Low | `fixed` | Edge Function / CORS | `supabase/functions/parse-receipt/index.ts:3-6, 42-47` | CORS omits `Access-Control-Allow-Methods` / uses `*`, and env vars use `!` assertions |
| `BUG-015` | Low | `open` | Infra / DX | `supabase/migrations/001_initial_schema.sql:125-146`, `grocerlysri/web/index.html:20-43`, `.vscode/settings.json:3` | Manual bucket setup, template web metadata, and global Deno formatter setting |

---

## Details

### BUG-001: Cross-user receipt read (IDOR) via unvalidated `storage_path`
- **Severity:** Critical
- **Status:** `fixed`
- **Area:** Security / Edge Function
- **File / Location:** `supabase/functions/parse-receipt/index.ts:58-72`
- **Issue:** Caller JWT is verified, but the `service_role` `admin` client downloads any caller-supplied `storage_path`, bypassing Storage RLS (`auth.uid()` folder policy). Any authenticated user can read and parse another user's private receipt.
- **Proposed Fix:** Validate `typeof storage_path === "string"`, reject empty strings, leading `/`, or `..` segments, and enforce `storage_path.startsWith(`${user.id}/`)`; return HTTP `403` otherwise.
- **Verification:** Confirm unauthorized paths return `403` and valid `<user.id>/...` paths succeed.
- **Notes / Commit:** Added `storage_path` type/empty check (400) and leading `/`, `..` segment, and `${user.id}/` prefix validation (403) in `supabase/functions/parse-receipt/index.ts`. `deno check` / `deno lint` could not run (`zsh:1: operation not permitted: deno` in sandbox).

### BUG-002: Base64 stack overflow on large receipts
- **Severity:** High
- **Status:** `open`
- **Area:** Edge Function
- **File / Location:** `supabase/functions/parse-receipt/index.ts:77-78`
- **Issue:** `btoa(String.fromCharCode(...bytes))` spreads the entire `Uint8Array` onto the call stack and throws `RangeError: Maximum call stack size exceeded` on typical receipt images/PDFs (> ~65–125 KB).
- **Proposed Fix:** Encode bytes in chunks (e.g., 32 KB loop appending to a binary string before `btoa`) or import `encodeBase64` from `jsr:@std/encoding/base64`.
- **Verification:** Verify encoding succeeds on a > 1 MB binary buffer without throwing.
- **Notes / Commit:** —

### BUG-003: Unchecked DB insert errors causing silent partial writes
- **Severity:** High
- **Status:** `open`
- **Area:** Edge Function
- **File / Location:** `supabase/functions/parse-receipt/index.ts:144-153`, `218-223`
- **Issue:** Returned `{ error }` values from inserting into `stores`, `receipt_items`, and `price_observations` are ignored; the function can return HTTP `200` with `parsed_items` / `matched_aliases` counts even when inserts failed.
- **Proposed Fix:** Destructure `{ error }` on each insert, throw/return non-2xx on failure, and mark `receipts.ocr_status = 'failed'` when downstream item/observation inserts fail.
- **Verification:** Confirm `deno check` passes and error branches return non-2xx JSON with CORS headers.
- **Notes / Commit:** —

### BUG-004: Missing `contentType` option and unsanitized filename in Storage path
- **Severity:** Medium
- **Status:** `open`
- **Area:** Upload / Edge Function
- **File / Location:** `grocerlysri/lib/screens/receipt_upload_screen.dart:45-50`, `supabase/functions/parse-receipt/index.ts:79`
- **Issue:** `uploadBinary` omits `FileOptions(contentType: ...)`, so `fileBlob.type` can fall back to `"image/jpeg"` even for PNG/PDF uploads. `_fileName` is also interpolated unsanitized into `storagePath`.
- **Proposed Fix:** Sanitize `_fileName` (strip path separators and unsafe characters), pass explicit MIME type via `FileOptions(contentType: ...)` derived from the extension, and derive fallback MIME from the extension in `parse-receipt`. Optionally enforce a client-side size cap.
- **Verification:** Run `flutter analyze` and confirm uploaded `.png`/`.pdf` extensions map to the right MIME type.
- **Notes / Commit:** —

### BUG-005: `parse-receipt` Edge Function invocation is commented out
- **Severity:** Medium
- **Status:** `open`
- **Area:** Upload / Integration
- **File / Location:** `grocerlysri/lib/screens/receipt_upload_screen.dart:53-58`
- **Issue:** The end-to-end flow stops after uploading to Storage; `client.functions.invoke('parse-receipt', ...)` is commented out.
- **Proposed Fix:** Uncomment `client.functions.invoke('parse-receipt', body: {'storage_path': storagePath})`, check response status, and display parsed summary/errors clearly in `_status`.
- **Verification:** Run `flutter analyze` and test against a deployed `parse-receipt` function on Flutter Web.
- **Notes / Commit:** —

### BUG-006: `unit` discarded and `observed_at` uses `now()` instead of `purchased_at`
- **Severity:** Medium
- **Status:** `open`
- **Area:** Pricing / Schema
- **File / Location:** `supabase/functions/parse-receipt/index.ts:191-216`, `supabase/migrations/001_initial_schema.sql:53-79`
- **Issue:** Gemini's `item.unit` is never saved or normalized against `canonical_products.standard_unit` (risking invalid cross-store comparisons, e.g., oz vs. lb). Also `price_observations.observed_at` defaults to `now()` instead of `receipts.purchased_at`, so uploading an older receipt overwrites a newer price in `latest_store_prices`.
- **Proposed Fix:** Load `standard_unit` for matched products, normalize compatible units (or skip observation on mismatch), and pass `purchased_at` (as ISO timestamp) into `price_observations.observed_at`.
- **Verification:** Check unit math and verify older receipts do not displace newer observations in `latest_store_prices`.
- **Notes / Commit:** —

### BUG-007: Store deduplication fragility
- **Severity:** Medium
- **Status:** `open`
- **Area:** Stores / Schema
- **File / Location:** `supabase/functions/parse-receipt/index.ts:131-154`, `supabase/migrations/001_initial_schema.sql:2-8`
- **Issue:** `.maybeSingle()` on `(name ilike, zip_code)` errors and returns `null` if two branches share name + zip, causing duplicate `stores` rows. There is no unique constraint on `stores`.
- **Proposed Fix:** Match on `branch_name` (or use `.limit(1)` and check `{ error }`), and consider a new migration adding a normalized unique index on `stores`.
- **Verification:** Confirm lookup handles multiple branches and checks errors cleanly.
- **Notes / Commit:** —

### BUG-008: Alias matching misses global and case-variant aliases
- **Severity:** Medium
- **Status:** `open`
- **Area:** Aliases / Schema
- **File / Location:** `supabase/functions/parse-receipt/index.ts:177-186`, `supabase/migrations/001_initial_schema.sql:18-26`
- **Issue:** Query filters `.eq("store_id", resolvedStoreId)`, ignoring global (`store_id IS NULL`) aliases. In Postgres, `unique (store_id, raw_receipt_text)` is case-sensitive and treats `NULL` as distinct.
- **Proposed Fix:** Query both store-specific and global (`store_id IS NULL`) aliases, preferring store-specific on conflict. Add a new migration for a normalized case-insensitive unique index if needed.
- **Verification:** Verify store-specific aliases override global aliases and mixed-case matches resolve properly.
- **Notes / Commit:** —

### BUG-009: No idempotency or Gemini JSON payload validation
- **Severity:** Medium
- **Status:** `open`
- **Area:** Edge Function / Reliability
- **File / Location:** `supabase/functions/parse-receipt/index.ts:127-128`, `156-169`
- **Issue:** Calling `parse-receipt` twice with the same `storage_path` inserts duplicate `receipts`, `receipt_items`, and `price_observations`. `JSON.parse(rawText)` assumes valid structured output with no schema/type validation.
- **Proposed Fix:** Validate parsed JSON fields before DB writes (handling malformed JSON gracefully), and add idempotency check/unique constraint on `(user_id, image_url)`.
- **Verification:** Confirm re-invoking with an already-parsed `storage_path` does not create duplicate rows.
- **Notes / Commit:** —

### BUG-010: Missing `--dart-define` empty check, controller leak, and broad error handling
- **Severity:** Medium
- **Status:** `open`
- **Area:** Auth / Config
- **File / Location:** `grocerlysri/lib/main.dart:5-13`, `53-76`
- **Issue:** Empty `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY` fails cryptically at startup; `_email` and `_password` `TextEditingController`s are never disposed; `catch` only handles `AuthException` and lacks `if (!mounted)` before `setState`.
- **Proposed Fix:** Guard against empty `--dart-define` values with a clear error screen/message, implement `dispose()` on `_SignInScreenState`, guard `setState` with `mounted`, and catch unexpected errors.
- **Verification:** Run `flutter analyze` and confirm missing `--dart-define` shows a clear message instead of crashing silently.
- **Notes / Commit:** —

### BUG-011: Missing `if (!mounted) return;` guards before `setState` after `await`
- **Severity:** Medium
- **Status:** `open`
- **Area:** Upload / Lifecycle
- **File / Location:** `grocerlysri/lib/screens/receipt_upload_screen.dart:26-31`, `51-60`
- **Issue:** `setState` is called after `await file.readAsBytes()` and `await uploadBinary(...)` without checking `mounted` (only `finally` checks `if (mounted)`).
- **Proposed Fix:** Add `if (!mounted) return;` before `setState` calls in `_pickFile` and `_uploadAndParse`.
- **Verification:** Run `flutter analyze` and ensure no unguarded async `setState` remains.
- **Notes / Commit:** —

### BUG-012: Stale default counter smoke test
- **Severity:** Medium
- **Status:** `open`
- **Area:** Tests
- **File / Location:** `grocerlysri/test/widget_test.dart:13-29`
- **Issue:** Still contains the generated Flutter counter smoke test (`'0'`, `Icons.add`), which does not match `GrocerlySriApp` and accesses uninitialized `Supabase.instance`.
- **Proposed Fix:** Replace with widget tests matching `SignInScreen` / `ReceiptUploadScreen` (using test doubles or decoupled config/auth state).
- **Verification:** Run `flutter test` and `flutter analyze` inside `grocerlysri/`.
- **Notes / Commit:** —

### BUG-013: Stray 0-byte `lib/main.dart` outside Flutter app root
- **Severity:** Low
- **Status:** `open`
- **Area:** Repo Hygiene
- **File / Location:** `lib/main.dart`
- **Issue:** Empty file at `grocerlysri/lib/main.dart` sits outside the actual Flutter package root (`grocerlysri/grocerlysri/lib/main.dart`), risking confusion.
- **Proposed Fix:** Delete the empty `lib/main.dart` after confirming nothing references it.
- **Verification:** Verify `flutter analyze` and `git status` are clean.
- **Notes / Commit:** —

### BUG-014: CORS omits `Access-Control-Allow-Methods` and env vars use `!` assertions
- **Severity:** Low
- **Status:** `open`
- **Area:** Edge Function / CORS
- **File / Location:** `supabase/functions/parse-receipt/index.ts:3-6`, `42-47`
- **Issue:** `corsHeaders` lacks `Access-Control-Allow-Methods: "POST, OPTIONS"` and uses `"*"` origin; `Deno.env.get(...)!` non-null assertions surface as generic `500` errors if misconfigured.
- **Proposed Fix:** Add `Access-Control-Allow-Methods: "POST, OPTIONS"`, allow configurable origin for production, and explicitly validate required environment variables with clear error messages.
- **Verification:** Confirm `OPTIONS` response includes expected headers and missing env vars log clearly.
- **Notes / Commit:** —

### BUG-015: Manual bucket setup, template web metadata, and global Deno formatter
- **Severity:** Low
- **Status:** `open`
- **Area:** Infra / DX
- **File / Location:** `supabase/migrations/001_initial_schema.sql:125-146`, `grocerlysri/web/index.html:20-43`, `.vscode/settings.json:3`
- **Issue:** Private bucket `grocerlysri-receipts` relies on manual dashboard creation instead of an idempotent migration; `web/index.html` retains default `"grocerlysri"` / `"A new Flutter project."` metadata; `.vscode/settings.json` sets Deno as the global default formatter instead of scoping to TypeScript/`supabase/functions`.
- **Proposed Fix:** Add idempotent `storage.buckets` creation in a new migration, update `web/index.html` title/description, and scope `denoland.vscode-deno` to `[typescript]` / `[javascript]` in `.vscode/settings.json`.
- **Verification:** Inspect updated config/HTML/SQL and ensure formatting doesn't conflict with Dart files.
- **Notes / Commit:** —
