-- ============================================================
-- Device admin + profile mở rộng (chạy 1 lần trong Supabase SQL Editor)
--
-- profiles:        + display_name (tên người dùng), + password
-- device_flags:    + enabled (công tắc khoá TỪNG máy), + password
--
-- ⚠️ BẢO MẬT: cột password lưu PLAINTEXT — ai đọc được bảng
-- (kể cả bạn trong Table Editor) đều thấy mật khẩu thật của user.
-- Chỉ an toàn nếu RLS của profiles/device_flags giới hạn đúng
-- (xem phần RLS bên dưới — bắt buộc kiểm tra trước khi chạy app).
-- ============================================================

-- ---------- profiles ----------
alter table public.profiles
    add column if not exists display_name text,
    add column if not exists password text;

-- ---------- device_flags ----------
alter table public.device_flags
    add column if not exists enabled boolean not null default true,
    add column if not exists password text;

-- ---------- RPC is_device_blocked ----------
-- Máy bị khoá CHỈ KHI có row trong device_flags với enabled = true.
-- Chủ app mở khoá 1 máy: set enabled = false cho row đó trong Table Editor
-- (hoặc xoá row). Máy chưa từng báo cáo → không có row → không bị khoá.
create or replace function public.is_device_blocked(did text)
returns boolean
language sql
stable
as $$
    select coalesce(
        (select f.enabled from public.device_flags f
          where f.device_id = did limit 1),
        false)
$$;

-- ---------- RLS (kiểm tra, không bắt buộc chạy lại nếu đã có) ----------
-- profiles: user chỉ đọc/ghi row của chính mình — mật khẩu không lộ qua API.
-- alter table public.profiles enable row level security;
-- create policy "own profile" on public.profiles
--     for all using (user_id = auth.uid()) with check (user_id = auth.uid());
--
-- device_flags: KHÔNG cho user thường đọc (chứa password + ip) — chỉ service
-- role (dashboard) đụng tới. Nếu bảng đang public-read thì phải siết lại:
-- alter table public.device_flags enable row level security;
-- (và không tạo policy select cho anon/authenticated)
