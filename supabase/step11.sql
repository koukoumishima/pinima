-- PinIma step11: コメント
create table public.comments (
  id uuid primary key default gen_random_uuid(),
  pin_id uuid not null references public.pins (id) on delete cascade,
  user_id uuid not null references auth.users (id),
  body text not null check (char_length(btrim(body)) >= 1 and char_length(body) <= 200),
  created_at timestamptz not null default now()
);
alter table public.comments enable row level security;
grant select, insert, delete on public.comments to authenticated;
create policy "read comments on visible pins" on public.comments
  for select to authenticated
  using (exists (select 1 from public.pins p where p.id = pin_id and p.expires_at > now()
    and (p.user_id = (select auth.uid()) or exists (
      select 1 from public.friendships f where f.status='accepted'
        and ((f.requester_id=(select auth.uid()) and f.addressee_id=p.user_id)
          or (f.addressee_id=(select auth.uid()) and f.requester_id=p.user_id))))));
create policy "add own comment" on public.comments
  for insert to authenticated
  with check (user_id = (select auth.uid()) and exists (select 1 from public.pins p where p.id = pin_id and p.expires_at > now()
    and (p.user_id = (select auth.uid()) or exists (
      select 1 from public.friendships f where f.status='accepted'
        and ((f.requester_id=(select auth.uid()) and f.addressee_id=p.user_id)
          or (f.addressee_id=(select auth.uid()) and f.requester_id=p.user_id))))));
create policy "delete own comment" on public.comments
  for delete to authenticated using (user_id = (select auth.uid()));
