-- ขั้นที่ 1.2: รายการสินค้าและหมวดของเมนูลูกค้า อัปเดตสดจากแอป POS (ไม่ต้องส่งออก menu.json)
-- วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์นี้ → Run (รันซ้ำได้)
create table if not exists public.menu_catalog (
  id int primary key default 1 check (id = 1),
  data jsonb not null,
  updated_at timestamptz not null default now()
);
drop trigger if exists menu_touch on public.menu_catalog;
create trigger menu_touch before insert or update on public.menu_catalog for each row execute function public.touch_updated_at();

alter table public.menu_catalog enable row level security;
drop policy if exists "anyone reads menu" on public.menu_catalog;
create policy "anyone reads menu" on public.menu_catalog for select to anon, authenticated using (true);
drop policy if exists "shop writes menu" on public.menu_catalog;
create policy "shop writes menu" on public.menu_catalog for all to authenticated using (true) with check (true);

grant select on public.menu_catalog to anon, authenticated;
grant insert, update on public.menu_catalog to authenticated;
