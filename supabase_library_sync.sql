-- ============================================================
-- MilYan — đồng bộ thư viện (liked songs / playlists / history)
-- Chạy 1 lần trong Supabase Dashboard → SQL Editor.
-- Mỗi user chỉ đọc/ghi dữ liệu của chính mình (RLS).
-- ============================================================

-- ---------- liked_songs ----------
create table if not exists public.liked_songs (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  song_id text not null,
  song_metadata jsonb,
  created_at timestamptz not null default now(),
  primary key (user_id, song_id)
);
alter table public.liked_songs enable row level security;
create policy "liked doc cua minh" on public.liked_songs
  for select using (auth.uid() = user_id);
create policy "liked ghi cua minh" on public.liked_songs
  for insert with check (auth.uid() = user_id);
create policy "liked sua cua minh" on public.liked_songs
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "liked xoa cua minh" on public.liked_songs
  for delete using (auth.uid() = user_id);

-- ---------- playlists ----------
create table if not exists public.playlists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  cover_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.playlists enable row level security;
create policy "playlist doc cua minh" on public.playlists
  for select using (auth.uid() = user_id);
create policy "playlist ghi cua minh" on public.playlists
  for insert with check (auth.uid() = user_id);
create policy "playlist sua cua minh" on public.playlists
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "playlist xoa cua minh" on public.playlists
  for delete using (auth.uid() = user_id);

-- ---------- playlist_items ----------
create table if not exists public.playlist_items (
  id uuid primary key default gen_random_uuid(),
  playlist_id uuid not null references public.playlists(id) on delete cascade,
  song_id text not null,
  song_metadata jsonb,
  position int4 not null default 0,
  added_at timestamptz not null default now(),
  unique (playlist_id, song_id)
);
alter table public.playlist_items enable row level security;
-- Quyền theo chủ playlist: chỉ owner playlist mới đụng được items.
create policy "items doc cua minh" on public.playlist_items
  for select using (exists (select 1 from public.playlists p
                            where p.id = playlist_id and p.user_id = auth.uid()));
create policy "items ghi cua minh" on public.playlist_items
  for insert with check (exists (select 1 from public.playlists p
                                 where p.id = playlist_id and p.user_id = auth.uid()));
create policy "items sua cua minh" on public.playlist_items
  for update using (exists (select 1 from public.playlists p
                            where p.id = playlist_id and p.user_id = auth.uid()))
  with check (exists (select 1 from public.playlists p
                      where p.id = playlist_id and p.user_id = auth.uid()));
create policy "items xoa cua minh" on public.playlist_items
  for delete using (exists (select 1 from public.playlists p
                            where p.id = playlist_id and p.user_id = auth.uid()));

-- ---------- listening_history ----------
create table if not exists public.listening_history (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  song_id text not null,
  song_metadata jsonb,
  played_at timestamptz not null default now(),
  play_count int4 not null default 1,
  primary key (user_id, song_id)
);
alter table public.listening_history enable row level security;
create policy "history doc cua minh" on public.listening_history
  for select using (auth.uid() = user_id);
create policy "history ghi cua minh" on public.listening_history
  for insert with check (auth.uid() = user_id);
create policy "history sua cua minh" on public.listening_history
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "history xoa cua minh" on public.listening_history
  for delete using (auth.uid() = user_id);
create index if not exists listening_history_user_played
  on public.listening_history (user_id, played_at desc);

-- Giới hạn 200 bài gần nhất mỗi user (trigger sau mỗi insert/update).
create or replace function public.listening_history_trim()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from public.listening_history
  where user_id = new.user_id
    and played_at < (select played_at from public.listening_history
                     where user_id = new.user_id
                     order by played_at desc offset 200 limit 1);
  return new;
end $$;
drop trigger if exists listening_history_trim on public.listening_history;
create trigger listening_history_trim
  after insert or update on public.listening_history
  for each row execute function public.listening_history_trim();

-- Ghi 1 lượt nghe: nghe lại bài cũ → cập nhật played_at + tăng play_count.
-- Gọi qua POST /rest/v1/rpc/record_play {"p_song_id": "...", "p_metadata": {...}}
create or replace function public.record_play(p_song_id text, p_metadata jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.listening_history (user_id, song_id, song_metadata, played_at, play_count)
  values (auth.uid(), p_song_id, p_metadata, now(), 1)
  on conflict (user_id, song_id) do update
    set played_at = now(), play_count = public.listening_history.play_count + 1;
end $$;
grant execute on function public.record_play(text, jsonb) to authenticated;
