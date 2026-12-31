-- PinIma step8: アカウント（アイコン）
alter table public.profiles add column avatar_path text;
insert into storage.buckets (id, name, public) values ('avatars', 'avatars', false)
on conflict (id) do nothing;
create policy "upload own avatar" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "update own avatar" on storage.objects
  for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "read friend avatar" on storage.objects
  for select to authenticated
  using (bucket_id = 'avatars' and exists (
    select 1 from public.profiles pr
    where pr.avatar_path = name
      and (pr.id = (select auth.uid()) or exists (
        select 1 from public.friendships f
        where f.status = 'accepted'
          and ((f.requester_id = (select auth.uid()) and f.addressee_id = pr.id)
            or (f.addressee_id = (select auth.uid()) and f.requester_id = pr.id))
      ))
  ));
