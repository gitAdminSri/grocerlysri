-- 1. Core catalog & store tables
create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  branch_name text,
  zip_code text not null default '00000',
  created_at timestamptz not null default now()
);

create table if not exists public.canonical_products (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  category text,
  standard_unit text not null default 'count', -- oz, lb, count, gal, l
  created_at timestamptz not null default now()
);

create table if not exists public.product_aliases (
  id uuid primary key default gen_random_uuid(),
  store_id uuid references public.stores(id) on delete cascade,
  raw_receipt_text text not null,
  canonical_product_id uuid not null references public.canonical_products(id) on delete cascade,
  default_unit_size numeric(10, 4),
  created_at timestamptz not null default now(),
  unique (store_id, raw_receipt_text)
);

-- 2. User-owned receipts & line items
create table if not exists public.receipts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  store_id uuid references public.stores(id) on delete set null,
  purchased_at date not null default current_date,
  subtotal numeric(10, 2),
  tax_amount numeric(10, 2) default 0,
  total_amount numeric(10, 2) not null default 0,
  image_url text,
  ocr_status text not null default 'pending',
  created_at timestamptz not null default now()
);

create table if not exists public.receipt_items (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references public.receipts(id) on delete cascade,
  raw_text text not null,
  canonical_product_id uuid references public.canonical_products(id) on delete set null,
  quantity numeric(10, 3) not null default 1,
  unit_size numeric(10, 4),
  line_total numeric(10, 2) not null default 0,
  unit_price numeric(10, 4),
  created_at timestamptz not null default now()
);

-- 3. Price observations & latest store prices view
create table if not exists public.price_observations (
  id uuid primary key default gen_random_uuid(),
  canonical_product_id uuid not null references public.canonical_products(id) on delete cascade,
  store_id uuid not null references public.stores(id) on delete cascade,
  unit_price numeric(10, 4) not null,
  source text not null default 'receipt',
  source_receipt_id uuid references public.receipts(id) on delete set null,
  is_promo boolean not null default false,
  observed_at timestamptz not null default now()
);

create index if not exists idx_receipts_user_id on public.receipts(user_id);
create index if not exists idx_receipt_items_receipt_id on public.receipt_items(receipt_id);
create index if not exists idx_price_obs_product_store on public.price_observations(canonical_product_id, store_id, observed_at desc);

create or replace view public.latest_store_prices
with (security_invoker = true) as
select distinct on (canonical_product_id, store_id)
  canonical_product_id,
  store_id,
  unit_price,
  is_promo,
  observed_at
from public.price_observations
order by canonical_product_id, store_id, observed_at desc;

-- 4. Enable RLS & owner-scoped policies
alter table public.stores enable row level security;
alter table public.canonical_products enable row level security;
alter table public.product_aliases enable row level security;
alter table public.receipts enable row level security;
alter table public.receipt_items enable row level security;
alter table public.price_observations enable row level security;

-- Catalog/stores readable by authenticated users (writes via service role / Edge Function)
create policy "Authenticated read stores"
on public.stores for select to authenticated using (true);

create policy "Authenticated read canonical_products"
on public.canonical_products for select to authenticated using (true);

create policy "Authenticated read product_aliases"
on public.product_aliases for select to authenticated using (true);

-- Receipts owned by auth.uid()
create policy "Users manage own receipts"
on public.receipts for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

-- Receipt items inherit ownership via receipts
create policy "Users manage own receipt_items"
on public.receipt_items for all to authenticated
using (
  exists (
    select 1 from public.receipts r
    where r.id = receipt_id and r.user_id = (select auth.uid())
  )
)
with check (
  exists (
    select 1 from public.receipts r
    where r.id = receipt_id and r.user_id = (select auth.uid())
  )
);

-- Price observations readable by authenticated users (insert via Edge Function / service role)
create policy "Authenticated read price_observations"
on public.price_observations for select to authenticated using (true);

-- 5. Private bucket policies for grocerlysri-receipts (<auth.uid()>/filename)
-- Note: create the bucket `grocerlysri-receipts` (Private) in Storage first if it doesn't exist.
create policy "Users upload own receipts"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'grocerlysri-receipts'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy "Users read own receipts"
on storage.objects for select to authenticated
using (
  bucket_id = 'grocerlysri-receipts'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy "Users delete own receipts"
on storage.objects for delete to authenticated
using (
  bucket_id = 'grocerlysri-receipts'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);