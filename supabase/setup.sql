-- ตั้งค่าฐานข้อมูล Supabase สำหรับอากงผลไม้ตลาดไท (ไฟล์เดียวจบ: ออเดอร์จากเมนู + สินค้าหมด + เมนูสดจาก POS)
-- วิธีใช้: Supabase → SQL Editor → New query → วางทั้งไฟล์นี้ → Run (รันซ้ำได้ ไม่เสียข้อมูล)

-- 1) สถานะร้าน: เปิด/ปิดรับออเดอร์จากเมนู (มีแถวเดียว)
create table if not exists public.shop_state (
  id int primary key default 1 check (id = 1),
  ordering_open boolean not null default true,
  updated_at timestamptz not null default now()
);
insert into public.shop_state (id) values (1) on conflict (id) do nothing;

-- 2) ออเดอร์จากลูกค้า
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  table_no text not null default '' check (char_length(table_no) <= 20),
  customer text not null default '' check (char_length(customer) <= 40),
  note text not null default '' check (char_length(note) <= 200),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 30),
  device text not null default '' check (char_length(device) <= 40),
  status text not null default 'new' check (status in ('new', 'accepted', 'rejected')),
  handled_at timestamptz
);
create index if not exists orders_status_idx on public.orders (status, created_at);
create index if not exists orders_device_idx on public.orders (device, created_at);

-- กันสแปม: เครื่องเดียวส่งได้ไม่เกิน 3 ออเดอร์ใน 5 นาที, ทั้งร้านไม่เกิน 40 ออเดอร์ที่ยังไม่รับใน 30 นาที
create or replace function public.orders_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not (select ordering_open from shop_state where id = 1) then
    raise exception 'ordering closed';
  end if;
  if (select count(*) from orders where device = new.device and created_at > now() - interval '5 minutes') >= 3 then
    raise exception 'too many orders from this device';
  end if;
  if (select count(*) from orders where status = 'new' and created_at > now() - interval '30 minutes') >= 40 then
    raise exception 'too many pending orders';
  end if;
  new.status := 'new';
  new.created_at := now();
  new.handled_at := null;
  return new;
end $$;
drop trigger if exists orders_guard on public.orders;
create trigger orders_guard before insert on public.orders for each row execute function public.orders_guard();

-- updated_at อัตโนมัติ
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists shop_touch on public.shop_state;
create trigger shop_touch before update on public.shop_state for each row execute function public.touch_updated_at();

-- ลูกค้าเช็กสถานะออเดอร์ของตัวเองได้ (ต้องรู้รหัสออเดอร์) โดยไม่เห็นออเดอร์คนอื่น
create or replace function public.order_status(order_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select status from orders where id = order_id;
$$;

-- ===== สิทธิ์ (RLS) =====
alter table public.shop_state enable row level security;
alter table public.orders enable row level security;

drop policy if exists "anyone reads shop state" on public.shop_state;
create policy "anyone reads shop state" on public.shop_state for select to anon, authenticated using (true);
drop policy if exists "shop updates shop state" on public.shop_state;
create policy "shop updates shop state" on public.shop_state for update to authenticated using (true) with check (true);

drop policy if exists "customers send orders" on public.orders;
create policy "customers send orders" on public.orders for insert to anon, authenticated with check (status = 'new');
drop policy if exists "shop reads orders" on public.orders;
create policy "shop reads orders" on public.orders for select to authenticated using (true);
drop policy if exists "shop updates orders" on public.orders;
create policy "shop updates orders" on public.orders for update to authenticated using (true) with check (true);

grant select on public.shop_state to anon, authenticated;
grant update on public.shop_state to authenticated;
grant insert on public.orders to anon, authenticated;
grant select, update on public.orders to authenticated;
grant execute on function public.order_status(uuid) to anon, authenticated;

-- 3) สถานะสินค้าหมด/มีของ ให้หน้าเมนูโชว์ "สินค้าหมด"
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

-- 4) รายการสินค้าและหมวดของเมนูลูกค้า อัปเดตสดจากแอป POS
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

-- ลบออเดอร์เก่าเกิน 30 วัน (รันเองได้ถ้าอยากเคลียร์)
-- delete from public.orders where created_at < now() - interval '30 days';
