insert into storage.buckets (id, name, public)
values ('pet-images', 'pet-images', false)
on conflict (id) do update
set public = excluded.public;

create or replace function public.can_access_pet_image_storage(object_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
    root_folder text := split_part(object_name, '/', 1);
    target_pet_id text := nullif(split_part(object_name, '/', 2), '');
begin
    if auth.uid() is null then
        return false;
    end if;

    if root_folder <> 'pets' or target_pet_id is null then
        return false;
    end if;

    return exists (
        select 1
        from public.pets p
        join public.household_members hm on hm.household_id = p.household_id
        where p.id::text = target_pet_id
          and hm.user_id = auth.uid()
          and hm.status = 'active'
    );
end;
$$;

revoke all on function public.can_access_pet_image_storage(text) from public;
grant execute on function public.can_access_pet_image_storage(text) to authenticated;

drop policy if exists "Household members can view pet images" on storage.objects;
create policy "Household members can view pet images"
on storage.objects for select
to authenticated
using (
    bucket_id = 'pet-images'
    and public.can_access_pet_image_storage(name)
);

drop policy if exists "Household members can upload pet images" on storage.objects;
create policy "Household members can upload pet images"
on storage.objects for insert
to authenticated
with check (
    bucket_id = 'pet-images'
    and public.can_access_pet_image_storage(name)
);

drop policy if exists "Household members can delete pet images" on storage.objects;
create policy "Household members can delete pet images"
on storage.objects for delete
to authenticated
using (
    bucket_id = 'pet-images'
    and public.can_access_pet_image_storage(name)
);
