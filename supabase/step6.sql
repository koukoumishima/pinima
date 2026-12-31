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
