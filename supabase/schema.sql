-- PinIma データベース設計図
-- Supabase の SQL Editor で実行した内容をここに残す。
-- 変更したらこのファイルも更新する（SPEC.md と並ぶ設計書）。

-- ピンのテーブル。1行 = 1ピン
create table public.pins (
  id uuid primary key default gen_random_uuid(),
  body text not null check (char_length(body) between 1 and 200),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours')
);

-- 行ごとのアクセス制御（RLS）を有効にする
alter table public.pins enable row level security;

-- テーブル自体への出入り許可（RLSの前に必要な門番）
grant select, insert on public.pins to anon, authenticated;

-- ステップ3（ログインなし）の間だけ、読む・書くを許可する。
-- 書き換え・削除は許可しない。
-- ステップ5で友達限定のルールに置き換える。
create policy "step3 anyone can read pins"
  on public.pins for select
  to anon, authenticated
  using (true);

create policy "step3 anyone can insert pins"
  on public.pins for insert
  to anon, authenticated
  with check (true);

-- ステップ4: ピンに投稿者を紐づける列を追加
alter table public.pins
  add column user_id uuid references auth.users (id);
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
-- ステップ6: Geminiクロスチェックの修正
-- SQL Editor でこのファイル全体を1回だけ実行する。

-- 1. friendships: 更新できる列を status だけに絞る
revoke update on public.friendships from authenticated;
grant update (status) on public.friendships to authenticated;

drop policy "addressee can accept" on public.friendships;
create policy "addressee can accept"
  on public.friendships for update to authenticated
  using ((select auth.uid()) = addressee_id and status = 'pending')
  with check ((select auth.uid()) = addressee_id and status = 'accepted');

-- 使っていない直接申請ルールを消す（招待リンクだけで繋がる）
drop policy "request friendship" on public.friendships;
revoke insert on public.friendships from authenticated;

-- 2. pins: 入れていい列だけに絞る（expires_at改ざん防止）
revoke insert on public.pins from authenticated;
grant insert (body, lat, lng, user_id) on public.pins to authenticated;

-- invites: 入れていい列だけに絞る（無期限招待の防止）
revoke insert on public.invites from authenticated;
grant insert (creator_id) on public.invites to authenticated;

-- invites のポリシーを操作ごとに分ける
drop policy "creator manages own invites" on public.invites;
create policy "creator reads own invites"
  on public.invites for select to authenticated
  using ((select auth.uid()) = creator_id);
create policy "creator creates own invites"
  on public.invites for insert to authenticated
  with check ((select auth.uid()) = creator_id);
create policy "creator deletes own invites"
  on public.invites for delete to authenticated
  using ((select auth.uid()) = creator_id);

-- 3. accept_invite: 同時クリックと pending 衝突を直す
create or replace function public.accept_invite(invite_token uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  inv public.invites%rowtype;
  me uuid := auth.uid();
  existing_status text;
begin
  if me is null then
    raise exception 'login required';
  end if;

  select * into inv from public.invites
  where token = invite_token
    and expires_at > now()
    and used_at is null
  for update;

  if not found then
    raise exception 'invalid invite';
  end if;

  if inv.creator_id = me then
    raise exception 'cannot accept own invite';
  end if;

  select status into existing_status
  from public.friendships
  where least(requester_id, addressee_id) = least(inv.creator_id, me)
    and greatest(requester_id, addressee_id) = greatest(inv.creator_id, me)
  for update;

  if existing_status = 'accepted' then
    raise exception 'already friends';
  elsif existing_status = 'pending' then
    update public.friendships
    set status = 'accepted'
    where least(requester_id, addressee_id) = least(inv.creator_id, me)
      and greatest(requester_id, addressee_id) = greatest(inv.creator_id, me);
  else
    insert into public.friendships (requester_id, addressee_id, status)
    values (inv.creator_id, me, 'accepted');
  end if;

  update public.invites set used_at = now() where token = invite_token;
end;
$$;

revoke execute on function public.accept_invite(uuid) from anon, public;
grant execute on function public.accept_invite(uuid) to authenticated;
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
-- PinIma step9: アイコン上書き用ポリシー補完
drop policy if exists "update own avatar" on storage.objects;
create policy "update own avatar" on storage.objects
  for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "read own avatar" on storage.objects
  for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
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
