# GrocerlySri (`grocerlysri`)

## Stack & Target
- Flutter/Dart (`com.grocerlysri.app`), starting with Flutter Web (Chrome), expanding to iOS/Android.
- Backend: Supabase (Auth, Postgres with RLS, Edge Functions, private Storage bucket `grocerlysri-receipts`).
- AI parsing: `supabase/functions/parse-receipt/index.ts` using Gemini structured JSON output.

## Key Conventions
- Never hardcode Supabase URLs, keys, or `GEMINI_API_KEY`; pass client config via `--dart-define`.
- Storage uploads must stay scoped under `<auth.uid()>/...` in `grocerlysri-receipts`.
- Keep cross-store comparisons anchored to `canonical_products` + `product_aliases` + `price_observations` (`latest_store_prices`).
- Match the `file_picker` API already used in `lib/screens/receipt_upload_screen.dart` rather than assuming `FilePicker.platform`.

## Verification
- After Dart changes, run `flutter analyze`.
- Before changing SQL/RLS, check impact on `receipts`, `receipt_items`, and `storage.objects` policies.