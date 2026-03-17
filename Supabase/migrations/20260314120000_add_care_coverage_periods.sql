do $$
begin
    if not exists (select 1 from pg_type where typname = 'care_coverage_category') then
        create type public.care_coverage_category as enum ('longWalk', 'parkVisit', 'withFriend', 'doggyDayCare', 'other');
    end if;
end
$$;

create table if not exists public.care_coverage_periods (
    id uuid primary key,
    pet_id uuid not null references public.pets(id) on delete cascade,
    household_id uuid not null references public.households(id) on delete cascade,
    created_by_user_id uuid not null references public.profiles(id) on delete cascade,
    category public.care_coverage_category not null,
    started_at timestamptz not null,
    ended_at timestamptz null,
    note text not null default '',
    is_deleted boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_care_coverage_periods_pet_started_at on public.care_coverage_periods (pet_id, started_at desc);
create index if not exists idx_care_coverage_periods_household on public.care_coverage_periods (household_id);
create index if not exists idx_care_coverage_periods_updated_at on public.care_coverage_periods (updated_at desc);

alter table public.care_coverage_periods enable row level security;

do $$
begin
    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_coverage_periods' and policyname = 'Members can view care coverage periods'
    ) then
        create policy "Members can view care coverage periods"
        on public.care_coverage_periods for select
        using (public.is_household_member(household_id));
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_coverage_periods' and policyname = 'Members can insert care coverage periods'
    ) then
        create policy "Members can insert care coverage periods"
        on public.care_coverage_periods for insert
        with check (
            public.is_household_member(household_id)
            and created_by_user_id = auth.uid()
        );
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_coverage_periods' and policyname = 'Members can update care coverage periods'
    ) then
        create policy "Members can update care coverage periods"
        on public.care_coverage_periods for update
        using (public.is_household_member(household_id))
        with check (public.is_household_member(household_id));
    end if;
end
$$;

drop trigger if exists care_coverage_periods_set_updated_at on public.care_coverage_periods;
create trigger care_coverage_periods_set_updated_at
before update on public.care_coverage_periods
for each row execute function public.set_updated_at();
