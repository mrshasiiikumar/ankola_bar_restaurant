
-- =====================================================
-- GARDEN COURT INVENTORY
-- Fresh Supabase database setup
-- =====================================================

create extension if not exists pgcrypto;

-- 1. PROFILES
create table public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    full_name text,
    role text not null default 'staff'
        check (role in ('admin', 'staff')),
    created_at timestamptz default now()
);

-- 2. BRANDS
create table public.brands (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    category text not null check (
        category in (
            'Brandy',
            'Whisky',
            'Rum',
            'Vodka',
            'Gin',
            'Beer',
            'Breezer',
            'Wine',
            'Water & Cool Drinks'
        )
    ),
    active boolean not null default true,
    created_at timestamptz default now(),
    display_order integer not null default 0,
    unique (category, name)
);

-- 3. BRAND VOLUMES
create table public.brand_volumes (
    id uuid primary key default gen_random_uuid(),
    brand_id uuid not null
        references public.brands(id) on delete cascade,
    volume_key text not null check (
        volume_key in (
            '2_litre', '1_litre', '650ml', 'full',
            '500ml', 'half', 'quarter', '250ml',
            '90ml', '60ml', '330ml'
        )
    ),
    unique (brand_id, volume_key)
);

-- 4. BRAND PRICES
create table public.brand_prices (
    id uuid primary key default gen_random_uuid(),
    brand_id uuid not null
        references public.brands(id) on delete cascade,
    volume_key text not null check (
        volume_key in (
            '2_litre', '1_litre', '650ml', 'full',
            '500ml', 'half', 'quarter', '250ml',
            '90ml', '60ml', '330ml'
        )
    ),
    rate numeric not null default 0 check (rate >= 0),
    updated_at timestamptz default now(),
    original_rate numeric not null default 0,
    unique (brand_id, volume_key)
);

-- 5. DAILY ENTRIES
create table public.daily_entries (
    id uuid primary key default gen_random_uuid(),
    entry_date date not null unique,
    created_by uuid references auth.users(id),
    created_at timestamptz default now(),
    updated_at timestamptz default now()
);

-- 6. DAILY ENTRY LINES
create table public.daily_entry_lines (
    id uuid primary key default gen_random_uuid(),
    entry_id uuid not null
        references public.daily_entries(id) on delete cascade,
    brand_id uuid not null
        references public.brands(id),
    volume_key text not null check (
        volume_key in (
            '2_litre', '1_litre', '650ml', 'full',
            '500ml', 'half', 'quarter', '250ml',
            '90ml', '60ml', '330ml'
        )
    ),
    opening_balance integer not null default 0
        check (opening_balance >= 0),
    received integer not null default 0
        check (received >= 0),
    closing_balance integer not null default 0
        check (closing_balance >= 0),
    rate numeric not null default 0
        check (rate >= 0),
    created_at timestamptz default now(),
    closing_balance_entered boolean not null default false,
    original_rate numeric default null,
    unique (entry_id, brand_id, volume_key),
    check (closing_balance <= opening_balance + received)
);

-- 7. DAILY EXPENSES
create table public.daily_expenses (
    id uuid primary key default gen_random_uuid(),
    entry_date date not null,
    reason text not null check (btrim(reason) <> ''),
    amount numeric not null default 0 check (amount >= 0),
    created_by uuid references auth.users(id),
    created_at timestamptz default now()
);

-- 8. INDEXES
create index idx_daily_expenses_date
    on public.daily_expenses(entry_date);

-- 9. ADMIN CHECK FUNCTION
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.profiles
        where id = (select auth.uid())
          and role = 'admin'
    );
$$;

-- 10. AUTOMATIC PROFILE CREATION
create or replace function public.new_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, full_name, role)
    values (
        new.id,
        coalesce(new.raw_user_meta_data ->> 'full_name', ''),
        'staff'
    )
    on conflict (id) do nothing;

    return new;
end;
$$;

create trigger auth_user_profile
after insert on auth.users
for each row
execute function public.new_profile();

-- 11. ENABLE ROW LEVEL SECURITY
alter table public.profiles enable row level security;
alter table public.brands enable row level security;
alter table public.brand_volumes enable row level security;
alter table public.brand_prices enable row level security;
alter table public.daily_entries enable row level security;
alter table public.daily_entry_lines enable row level security;
alter table public.daily_expenses enable row level security;

-- 12. PROFILES POLICIES
create policy "profile own or admin"
on public.profiles
for select
to authenticated
using (
    id = (select auth.uid()) or public.is_admin()
);

create policy "admin update profiles"
on public.profiles
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

-- 13. INVENTORY TABLE POLICIES
create policy "admin full access"
on public.brands
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy "admin full access"
on public.brand_volumes
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy "admin full access"
on public.brand_prices
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy "admin full access"
on public.daily_entries
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy "admin full access"
on public.daily_entry_lines
for all
to authenticated
using (public.is_admin())
with check (public.is_admin());

-- 14. DAILY EXPENSE POLICIES
create policy "Admins can view expenses"
on public.daily_expenses
for select
to authenticated
using (public.is_admin());

create policy "Admins can insert expenses"
on public.daily_expenses
for insert
to authenticated
with check (public.is_admin());

create policy "Admins can update expenses"
on public.daily_expenses
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy "Admins can delete expenses"
on public.daily_expenses
for delete
to authenticated
using (public.is_admin());

-- 15. TABLE PERMISSIONS
revoke all on public.profiles,
    public.brands,
    public.brand_volumes,
    public.brand_prices,
    public.daily_entries,
    public.daily_entry_lines,
    public.daily_expenses
from anon, public;

grant usage on schema public to authenticated;

grant select, update
on public.profiles
to authenticated;

grant select, insert, update, delete
on public.brands,
   public.brand_volumes,
   public.brand_prices,
   public.daily_entries,
   public.daily_entry_lines,
   public.daily_expenses
to authenticated;

grant execute on function public.is_admin()
to authenticated;

-- =====================================================
-- SETUP COMPLETE
--
-- Create a user in Supabase Authentication > Users.
-- Then assign admin role to that user's profile:
--
-- update public.profiles
-- set role = 'admin',
--     full_name = 'Garden Court Admin'
-- where id = 'PASTE-USER-UUID';
--
-- Add brands through the application.
-- =====================================================
