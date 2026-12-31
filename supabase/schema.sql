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
