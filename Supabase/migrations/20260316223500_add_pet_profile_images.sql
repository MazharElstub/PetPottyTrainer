do $$
begin
    if not exists (
        select 1 from information_schema.columns
        where table_schema = 'public'
          and table_name = 'pets'
          and column_name = 'profile_image_path'
    ) then
        alter table public.pets
        add column profile_image_path text;
    end if;
end
$$;

insert into storage.buckets (id, name, public)
values ('pet-images', 'pet-images', false)
on conflict (id) do update
set public = excluded.public;

do $$
begin
    if not exists (
        select 1 from pg_policies
        where schemaname = 'storage' and tablename = 'objects' and policyname = 'Household members can view pet images'
    ) then
        create policy "Household members can view pet images"
        on storage.objects for select
        to authenticated
        using (
            bucket_id = 'pet-images'
            and (storage.foldername(name))[1] = 'pets'
            and exists (
                select 1
                from public.pets p
                join public.household_members hm on hm.household_id = p.household_id
                where p.id::text = (storage.foldername(name))[2]
                  and hm.user_id = auth.uid()
                  and hm.status = 'active'
            )
        );
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'storage' and tablename = 'objects' and policyname = 'Household members can upload pet images'
    ) then
        create policy "Household members can upload pet images"
        on storage.objects for insert
        to authenticated
        with check (
            bucket_id = 'pet-images'
            and (storage.foldername(name))[1] = 'pets'
            and exists (
                select 1
                from public.pets p
                join public.household_members hm on hm.household_id = p.household_id
                where p.id::text = (storage.foldername(name))[2]
                  and hm.user_id = auth.uid()
                  and hm.status = 'active'
            )
        );
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'storage' and tablename = 'objects' and policyname = 'Household members can delete pet images'
    ) then
        create policy "Household members can delete pet images"
        on storage.objects for delete
        to authenticated
        using (
            bucket_id = 'pet-images'
            and (storage.foldername(name))[1] = 'pets'
            and exists (
                select 1
                from public.pets p
                join public.household_members hm on hm.household_id = p.household_id
                where p.id::text = (storage.foldername(name))[2]
                  and hm.user_id = auth.uid()
                  and hm.status = 'active'
            )
        );
    end if;
end
$$;
