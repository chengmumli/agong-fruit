-- ขั้นที่ 1.1: สถานะสินค้าหมด/มีของ ให้หน้าเมนูโชว์ "สินค้าหมด"
-- วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์นี้ → Run (รันซ้ำได้)
create table if not exists public.item_status (
  key text primary key check (char_length(key) <= 120),
  is_out boolean not null default false,
  updated_at timestamptz not null default now()
);
drop trigger if exists item_touch on public.item_status;
create trigger item_touch before insert or update on public.item_status for each row execute function public.touch_updated_at();

alter table public.item_status enable row level security;
drop policy if exists "anyone reads item status" on public.item_status;
create policy "anyone reads item status" on public.item_status for select to anon, authenticated using (true);
drop policy if exists "shop writes item status" on public.item_status;
create policy "shop writes item status" on public.item_status for all to authenticated using (true) with check (true);

grant select on public.item_status to anon, authenticated;
grant insert, update, delete on public.item_status to authenticated;
