-- PinIma step10: 反応
create table public.reactions (
  pin_id uuid not null references public.pins (id) on delete cascade,
  user_id uuid not null references auth.users (id),
  kind text not null check (kind in ('tasukatta','wakaru','imaiku')),
  created_at timestamptz not null default now(),
  primary key (pin_id, user_id, kind)
);
alter table public.reactions enable row level security;
grant select, insert, delete on public.reactions to authenticated;
create policy "read reactions on visible pins" on public.reactions
  for select to authenticated
  using (exists (select 1 from public.pins p where p.id = pin_id and p.expires_at > now()
    and (p.user_id = (select auth.uid()) or exists (
      select 1 from public.friendships f where f.status='accepted'
        and ((f.requester_id=(select auth.uid()) and f.addressee_id=p.user_id)
          or (f.addressee_id=(select auth.uid()) and f.requester_id=p.user_id))))));
create policy "add own reaction" on public.reactions
  for insert to authenticated
  with check (user_id = (select auth.uid()) and exists (select 1 from public.pins p where p.id = pin_id and p.expires_at > now()
    and (p.user_id = (select auth.uid()) or exists (
      select 1 from public.friendships f where f.status='accepted'
        and ((f.requester_id=(select auth.uid()) and f.addressee_id=p.user_id)
          or (f.addressee_id=(select auth.uid()) and f.requester_id=p.user_id))))));
create policy "remove own reaction" on public.reactions
  for delete to authenticated using (user_id = (select auth.uid()));
