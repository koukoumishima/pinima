-- PinIma step12: Geminiクロスチェック対応
alter table public.pins add constraint pins_photo_path_owner_check
  check (photo_path is null or (split_part(photo_path,'/',1)=user_id::text
    and char_length(photo_path) > char_length(user_id::text)+1 and photo_path not like '%..%'));
alter table public.profiles add constraint profiles_avatar_path_owner_check
  check (avatar_path is null or (split_part(avatar_path,'/',1)=id::text
    and char_length(avatar_path) > char_length(id::text)+1 and avatar_path not like '%..%'));
drop policy if exists "read friend photo" on storage.objects;
create policy "read friend photo" on storage.objects for select to authenticated
  using (bucket_id='pin-photos' and exists (select 1 from public.pins p
    where p.photo_path=name and (storage.foldername(name))[1]=p.user_id::text
      and p.expires_at>now() and (p.user_id=(select auth.uid()) or exists (
        select 1 from public.friendships f where f.status='accepted'
          and ((f.requester_id=(select auth.uid()) and f.addressee_id=p.user_id)
            or (f.addressee_id=(select auth.uid()) and f.requester_id=p.user_id))))));
drop policy if exists "read friend avatar" on storage.objects;
create policy "read friend avatar" on storage.objects for select to authenticated
  using (bucket_id='avatars' and exists (select 1 from public.profiles pr
    where pr.avatar_path=name and (storage.foldername(name))[1]=pr.id::text
      and (pr.id=(select auth.uid()) or exists (
        select 1 from public.friendships f where f.status='accepted'
          and ((f.requester_id=(select auth.uid()) and f.addressee_id=pr.id)
            or (f.addressee_id=(select auth.uid()) and f.requester_id=pr.id))))));
revoke insert on public.comments from authenticated;
grant insert (pin_id, user_id, body) on public.comments to authenticated;
revoke insert on public.reactions from authenticated;
grant insert (pin_id, user_id, kind) on public.reactions to authenticated;
revoke all on public.comments, public.reactions from anon;
update storage.buckets set file_size_limit=2097152,
  allowed_mime_types=array['image/jpeg','image/png','image/webp']
  where id in ('pin-photos','avatars');
