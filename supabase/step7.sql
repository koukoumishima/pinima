-- PinIma step7: 写真アップロード
alter table public.pins add column photo_path text;
alter table public.pins drop constraint pins_body_check;
alter table public.pins add constraint pins_body_check
  check (char_length(body) <= 200 and (char_length(btrim(body)) >= 1 or photo_path is not null));
revoke insert on public.pins from authenticated;
grant insert (body, lat, lng, user_id, photo_path) on public.pins to authenticated;

insert into storage.buckets (id, name, public) values ('pin-photos', 'pin-photos', false)
on conflict (id) do nothing;

create policy "upload own photo" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'pin-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "read friend photo" on storage.objects
  for select to authenticated
  using (bucket_id = 'pin-photos' and exists (
    select 1 from public.pins p
    where p.photo_path = name and p.expires_at > now()
      and (p.user_id = (select auth.uid()) or exists (
        select 1 from public.friendships f
        where f.status = 'accepted'
          and ((f.requester_id = (select auth.uid()) and f.addressee_id = p.user_id)
            or (f.addressee_id = (select auth.uid()) and f.requester_id = p.user_id))
      ))
  ));

create policy "delete own photo" on storage.objects
  for delete to authenticated
  using (bucket_id = 'pin-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
