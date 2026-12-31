# GrocerlySri Features & Backlog

This document tracks the planned features and implementation backlog for GrocerlySri across Web MVP, Mobile, and Live Pricing phases.

---

## Phase 1 - Web MVP & Core Pipeline

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Resolve `file_picker` API usage in `lib/screens/receipt_upload_screen.dart` and verify `flutter analyze` passes | `in-progress` | `flutter` | `ReceiptUploadScreen` uses the `file_picker` API matching `pubspec.lock` (`13.6.3`), uploads `Uint8List` bytes on Flutter Web to `<user_id>/<timestamp>_<filename>`, and `flutter analyze` passes with zero issues. |
| Harden `SignInScreen` error handling (surface non-`AuthException` errors) and verify `--dart-define` auth flow | `in-progress` | `flutter` | `SignInScreen` catches and displays both `AuthException` and unexpected non-`AuthException` errors in the UI; sign-in/sign-up/sign-out flows work end-to-end using `--dart-define` Supabase URL and anon/publishable key. |
| Verify Supabase tables (`stores`, `canonical_products`, `product_aliases`, `receipts`, `receipt_items`, `price_observations`), `latest_store_prices` view, RLS, and private `grocerlysri-receipts` (`<user_id>/...`) policies | `in-progress` | `supabase` | All 6 tables and `latest_store_prices` view exist with expected columns/constraints; RLS blocks cross-user reads/writes; `grocerlysri-receipts` storage policies enforce `<auth.uid()>/...` prefix for authenticated users. |
| Deploy `parse-receipt` Edge Function with Gemini structured JSON output, retry idempotency, and `price_observations` writes | `in-progress` | `edge-function`, `ml-ocr` | `parse-receipt` is deployed, validates caller ownership of `storage_path`, extracts structured receipt JSON via Gemini, handles retries idempotently without duplicate receipts/items, and inserts `price_observations` with proper error handling. |
| Build an Alias Mapping Queue UI to map unmapped `receipt_items` to `canonical_products`, persist `product_aliases`, and normalize `unit_price` by `standard_unit` | `in-progress` | `flutter`, `supabase` | UI lists unmapped `receipt_items`, lets the user select or create a `canonical_product`, saves the mapping to `product_aliases`, and updates/normalizes `unit_price` according to `standard_unit`. |
| Build Receipt History & Line-Item Review (edit quantities, `unit_size`, `line_total`, retry failed OCR) | `in-progress` | `flutter`, `edge-function` | Users can view past uploaded receipts and their status, edit `quantity`, `unit_size`, and `line_total` on extracted line items, and trigger an OCR retry for failed receipts. |
| Add a Price Comparison view querying `latest_store_prices` (lowest vs. highest store per item) | `in-progress` | `flutter`, `supabase` | View queries `latest_store_prices` and displays each canonical product's lowest-priced store, highest-priced store, and price spread. |

---

## Phase 2 - Mobile App (iOS & Android)

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Native camera receipt capture with auto-crop and offline upload retry queue | `in-progress` | `flutter` | Users can capture receipt photos on iOS/Android with automatic edge detection/crop; failed or offline uploads are queued locally and automatically retried when connectivity returns. |
| In-aisle barcode scanning (`mobile_scanner`) compared against historical low prices | `in-progress` | `flutter`, `supabase` | Scanning a product barcode via `mobile_scanner` resolves the item and displays its current/historical lowest recorded price from `price_observations`. |
| Share Sheet / digital receipt PDF ingestion | `pending` | `flutter`, `edge-function` | Users can share digital receipt PDFs/images from other apps into GrocerlySri via OS Share Sheet, uploading to `grocerlysri-receipts` and triggering `parse-receipt`. |
| Price-drop notifications for staples | `in-progress` | `flutter`, `supabase`, `edge-function` | Users can mark staple `canonical_products` to watch and receive push/local notifications when a new `price_observation` beats their target or historical low price. |

---

## Phase 3 - Live Pricing & "Where to Buy" Engine

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Official store APIs (where available) and weekly flyer ingestion alongside ZIP-scoped `price_observations` | `done` | `edge-function`, `ml-ocr`, `supabase` | Scheduled/triggered ingestion pipelines normalize official store API feeds and weekly flyer OCR data into ZIP-scoped `price_observations` with source attribution. |
| Single-store optimal basket calculator (with missing-item flags) | `done` | `flutter`, `supabase` | Given a shopping list, calculates total basket cost per store using ZIP-scoped prices, ranks the cheapest single store, and clearly flags any missing/unpriced items. |
| Split-basket recommender with minimum savings threshold and optional distance/drive-time weighting | `done` | `flutter`, `edge-function` | Computes multi-store split-basket recommendations only when savings exceed a user-configured minimum threshold, optionally factoring in store distance/drive-time penalties. |


---

## Phase 4 - Smart Shopping Lists & Household Collaboration

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Interactive shopping list with aisle/category grouping and check-off | `done` | `flutter`, `supabase` | Users can create and manage shopping lists, group items by `canonical_products.category`, and check off items in-store with persisted state. |
| Household / family shared lists and receipt pool | `done` | `flutter`, `supabase` | Users can create a household, invite members, and share shopping lists, staple watches, and receipt history via household-scoped RLS policies. |
| Pantry & inventory tracking with low-stock and expiry alerts | `done` | `flutter`, `supabase` | Purchased receipt items can be added to a pantry inventory with quantity and expiry dates; low-stock or expiring items can be added to the shopping list in one tap. |

---

## Phase 5 - Budgeting, Spend Analytics & Loyalty

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Monthly grocery budget and category/store spend dashboard | `pending` | `flutter`, `supabase` | Users can set a monthly grocery budget and view spend breakdowns by store, category, and week alongside estimated savings from optimal/promo picks. |
| Per-product price-history charts and shrinkflation alerts | `pending` | `flutter`, `supabase` | Product detail view renders historical `unit_price` trends from `price_observations` and flags when `unit_size` decreases without a proportional price drop. |
| Store loyalty card & digital coupon wallet | `pending` | `flutter` | Users can save store loyalty card barcodes/numbers for quick checkout scanning and apply store-specific coupon discounts in the basket optimizer. |

---

## Phase 6 - AI Meal Planning & Smart Replenishment

| Feature | Status | Owner Area | Acceptance Criteria |
| --- | --- | --- | --- |
| Weekly meal planner & recipe-to-shopping-list importer | `pending` | `flutter`, `edge-function` | Users can plan weekly meals, parse recipe ingredient lists, subtract items already in pantry inventory, and push missing ingredients to the active shopping list. |
| Predictive restock cadence ("Running Low" suggestions) | `pending` | `flutter`, `supabase` | Computes average purchase intervals per `canonical_product` from `receipt_items` and surfaces one-tap restock suggestions when a staple is due. |
