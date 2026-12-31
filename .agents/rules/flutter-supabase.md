---
description: GrocerlySri Flutter Web and Supabase conventions for receipt uploads, RLS, and pricing tables.
globs:
  - "lib/**/*.dart"
  - "supabase/**/*.sql"
  - "supabase/**/*.ts"
---

# Flutter & Supabase Rules (GrocerlySri)

- Match the `file_picker` API already present in `pubspec.lock` / `lib/screens/receipt_upload_screen.dart`; do not assume `FilePicker.platform` exists.
- Never hardcode Supabase URLs, anon/publishable keys, service-role keys, or `GEMINI_API_KEY`; use `--dart-define` in Dart and `Deno.env` in Edge Functions.
- Upload receipt files only to the private `grocerlysri-receipts` bucket under `<auth.uid()>/...`.
- Preserve `receipts` -> `receipt_items` and `canonical_products` + `product_aliases` -> `price_observations` (`latest_store_prices`) contracts.
- Keep diffs tightly scoped to the requested files and run `flutter analyze` after Dart edits.