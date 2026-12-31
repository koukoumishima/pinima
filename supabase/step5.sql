-- ステップ5: 友達限定（friendships / invites / profiles + RLS置き換え）
-- SQL Editor でこのファイル全体を1回だけ実行する。

-- 名前表示用の表
create table public.profiles (
  id uuid primary key references auth.users (id),
  display_name text not null check (char_length(display_name) between 1 and 30)
);
alter table public.profiles enable row level security;
grant select, insert, update on public.profiles to authenticated;

-- 友達関係の表（1組 = 1行、無向グラフの辺）
create table public.friendships (
  requester_id uuid not null references auth.users (id),
  addressee_id uuid not null references auth.users (id),
  status text not null check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  check (requester_id <> addressee_id)
);
create unique index friendships_pair_unique
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
alter table public.friendships enable row level security;
grant select, insert, update, delete on public.friendships to authenticated;

-- 招待チケットの表
create table public.invites (
  token uuid primary key default gen_random_uuid(),
  creator_id uuid not null references auth.users (id),
  expires_at timestamptz not null default (now() + interval '7 days'),
  used_at timestamptz
);
alter table public.invites enable row level security;
grant select, insert, delete on public.invites to authenticated;

-- friendships のルール
create policy "see own friendships"
  on public.friendships for select to authenticated
  using ((select auth.uid()) in (requester_id, addressee_id));

create policy "request friendship"
  on public.friendships for insert to authenticated
  with check ((select auth.uid()) = requester_id and status = 'pending');

-- 承認できるのは申請された側だけ
create policy "addressee can accept"
  on public.friendships for update to authenticated
  using ((select auth.uid()) = addressee_id and status = 'pending')
  with check (status = 'accepted');

create policy "either can delete friendship"
  on public.friendships for delete to authenticated
  using ((select auth.uid()) in (requester_id, addressee_id));

-- invites のルール（発行者本人だけ）
create policy "creator manages own invites"
  on public.invites for all to authenticated
  using ((select auth.uid()) = creator_id)
  with check ((select auth.uid()) = creator_id);

-- profiles のルール（自分と、繋がった友達だけ読める）
create policy "read own or friend profile"
  on public.profiles for select to authenticated
  using (
    (select auth.uid()) = id
    or exists (
      select 1 from public.friendships f
      where f.status = 'accepted'
        and ((f.requester_id = (select auth.uid()) and f.addressee_id = profiles.id)
          or (f.addressee_id = (select auth.uid()) and f.requester_id = profiles.id))
    )
  );

create policy "write own profile"
  on public.profiles for insert to authenticated
  with check ((select auth.uid()) = id);

create policy "update own profile"
  on public.profiles for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- 招待を受け取る窓口関数（管理者権限で動く係員）
create or replace function public.accept_invite(invite_token uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  inv public.invites%rowtype;
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'login required';
  end if;

  select * into inv from public.invites
  where token = invite_token
    and expires_at > now()
    and used_at is null;

  if not found then
    raise exception 'invalid invite';
  end if;

  if inv.creator_id = me then
    raise exception 'cannot accept own invite';
  end if;

  insert into public.friendships (requester_id, addressee_id, status)
  values (inv.creator_id, me, 'accepted')
  on conflict do nothing;

  update public.invites set used_at = now() where token = invite_token;
end;
$$;

revoke execute on function public.accept_invite(uuid) from anon, public;
grant execute on function public.accept_invite(uuid) to authenticated;

-- pins のルールを友達限定に置き換える（古い緩いルールを消す）
drop policy "step3 anyone can read pins" on public.pins;
drop policy "step3 anyone can insert pins" on public.pins;
revoke select, insert on public.pins from anon;
grant select, insert, delete on public.pins to authenticated;

create policy "read own or friend pins"
  on public.pins for select to authenticated
  using (
    expires_at > now()
    and (
      (select auth.uid()) = user_id
      or exists (
        select 1 from public.friendships f
        where f.status = 'accepted'
          and ((f.requester_id = (select auth.uid()) and f.addressee_id = pins.user_id)
            or (f.addressee_id = (select auth.uid()) and f.requester_id = pins.user_id))
      )
    )
  );

create policy "insert own pins"
  on public.pins for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "delete own pins"
  on public.pins for delete to authenticated
  using ((select auth.uid()) = user_id);
