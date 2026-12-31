-- Fix infinite recursion in RLS policy for public.household_members
-- by using a SECURITY DEFINER helper function.

create or replace function public.is_household_member(hid uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1
    from public.household_members
    where household_id = hid
      and user_id = auth.uid()
  );
$$;

drop policy if exists "Members read household_members" on public.household_members;

create policy "Members read household_members"
on public.household_members for select to authenticated
using (
  user_id = (select auth.uid())
  or public.is_household_member(household_id)
);
