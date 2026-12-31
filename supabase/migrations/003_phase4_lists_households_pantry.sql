-- Phase 4: Households, Interactive Shopping Lists, and Pantry Inventory

-- 1. Households & Membership
create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  invite_code text not null unique default substring(replace(gen_random_uuid()::text, '-', '') from 1 for 8),
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.household_members (
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id)
);

alter table public.households enable row level security;
alter table public.household_members enable row level security;

create policy "Members read their households"
on public.households for select to authenticated
using (
  created_by = (select auth.uid())
  or exists (
    select 1 from public.household_members hm
    where hm.household_id = id and hm.user_id = (select auth.uid())
  )
);

create policy "Users create households"
on public.households for insert to authenticated
with check (created_by = (select auth.uid()));

create policy "Members read household_members"
on public.household_members for select to authenticated
using (
  user_id = (select auth.uid())
  or exists (
    select 1 from public.household_members hm
    where hm.household_id = household_id and hm.user_id = (select auth.uid())
  )
);

create policy "Users join households"
on public.household_members for insert to authenticated
with check (user_id = (select auth.uid()));

-- 2. Shopping Lists & Items
create table if not exists public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Weekly Groceries',
  owner_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.shopping_list_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.shopping_lists(id) on delete cascade,
  canonical_product_id uuid references public.canonical_products(id) on delete set null,
  custom_name text not null,
  category text not null default 'Other',
  quantity numeric(10, 2) not null default 1,
  unit text not null default 'count',
  is_checked boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_shopping_list_items_list on public.shopping_list_items(list_id, category);

alter table public.shopping_lists enable row level security;
alter table public.shopping_list_items enable row level security;

create policy "Users manage own or household shopping_lists"
on public.shopping_lists for all to authenticated
using (
  owner_id = (select auth.uid())
  or (
    household_id is not null and exists (
      select 1 from public.household_members hm
      where hm.household_id = household_id and hm.user_id = (select auth.uid())
    )
  )
)
with check (owner_id = (select auth.uid()));

create policy "Users manage accessible shopping_list_items"
on public.shopping_list_items for all to authenticated
using (
  exists (
    select 1 from public.shopping_lists sl
    where sl.id = list_id
      and (
        sl.owner_id = (select auth.uid())
        or (
          sl.household_id is not null and exists (
            select 1 from public.household_members hm
            where hm.household_id = sl.household_id and hm.user_id = (select auth.uid())
          )
        )
      )
  )
)
with check (
  exists (
    select 1 from public.shopping_lists sl
    where sl.id = list_id
      and (
        sl.owner_id = (select auth.uid())
        or (
          sl.household_id is not null and exists (
            select 1 from public.household_members hm
            where hm.household_id = sl.household_id and hm.user_id = (select auth.uid())
          )
        )
      )
  )
);

-- 3. Pantry & Inventory Tracking
create table if not exists public.pantry_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  household_id uuid references public.households(id) on delete set null,
  canonical_product_id uuid references public.canonical_products(id) on delete set null,
  name text not null,
  category text not null default 'Pantry',
  quantity numeric(10, 2) not null default 1,
  low_stock_threshold numeric(10, 2) not null default 1,
  unit text not null default 'count',
  expires_at date,
  updated_at timestamptz not null default now()
);

create index if not exists idx_pantry_items_user on public.pantry_items(user_id, expires_at);

alter table public.pantry_items enable row level security;

create policy "Users manage own or household pantry_items"
on public.pantry_items for all to authenticated
using (
  user_id = (select auth.uid())
  or (
    household_id is not null and exists (
      select 1 from public.household_members hm
      where hm.household_id = household_id and hm.user_id = (select auth.uid())
    )
  )
)
with check (user_id = (select auth.uid()));
