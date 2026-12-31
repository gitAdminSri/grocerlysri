-- Phase 3: ZIP-scoped price_observations & ingestion run tracking

alter table public.price_observations
  add column if not exists zip_code text,
  add column if not exists valid_until timestamptz,
  add column if not exists source_metadata jsonb;

-- Backfill zip_code from stores where missing
update public.price_observations po
set zip_code = s.zip_code
from public.stores s
where po.store_id = s.id
  and po.zip_code is null;

create index if not exists idx_price_obs_zip_product
  on public.price_observations(zip_code, canonical_product_id, observed_at desc);

create or replace view public.latest_store_prices
with (security_invoker = true) as
select distinct on (po.canonical_product_id, po.store_id)
  po.canonical_product_id,
  po.store_id,
  coalesce(po.zip_code, s.zip_code) as zip_code,
  po.unit_price,
  po.source,
  po.is_promo,
  po.valid_until,
  po.observed_at
from public.price_observations po
join public.stores s on s.id = po.store_id
order by po.canonical_product_id, po.store_id, po.observed_at desc;

create table if not exists public.pricing_ingestion_runs (
  id uuid primary key default gen_random_uuid(),
  source_type text not null check (source_type in ('store_api', 'weekly_flyer')),
  store_id uuid references public.stores(id) on delete set null,
  zip_code text not null,
  status text not null default 'running' check (status in ('running', 'completed', 'failed')),
  items_ingested integer not null default 0,
  error_message text,
  started_at timestamptz not null default now(),
  completed_at timestamptz
);

alter table public.pricing_ingestion_runs enable row level security;

create policy "Authenticated read pricing_ingestion_runs"
on public.pricing_ingestion_runs for select to authenticated using (true);
