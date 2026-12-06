-- ตั้งค่าฐานข้อมูล Supabase สำหรับ POS สวนบ๊วยคุณพ่ออุหลง (ขั้นที่ 1: ออเดอร์จากเมนู + สถานะชุด)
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

-- 3) สถานะชุดเช่า (ตามรหัสชุด เช่น H01)
create table if not exists public.costume_status (
  code text primary key check (char_length(code) <= 20),
  is_out boolean not null default false,
  rental_id text not null default '',
  updated_at timestamptz not null default now()
);
create index if not exists costume_status_updated_idx on public.costume_status (updated_at);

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
drop trigger if exists costume_touch on public.costume_status;
create trigger costume_touch before insert or update on public.costume_status for each row execute function public.touch_updated_at();
drop trigger if exists shop_touch on public.shop_state;
create trigger shop_touch before update on public.shop_state for each row execute function public.touch_updated_at();

-- ลูกค้าเช็กสถานะออเดอร์ของตัวเองได้ (ต้องรู้รหัสออเดอร์) โดยไม่เห็นออเดอร์คนอื่น
create or replace function public.order_status(order_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select status from orders where id = order_id;
$$;

-- POS ตั้งสถานะชุด: ถ้าชุดถูกเช่าอยู่แล้วจากรายการอื่น จะตอบกลับว่า 'conflict'
create or replace function public.set_costume(p_code text, p_out boolean, p_rental text) returns text
language plpgsql security invoker set search_path = public as $$
declare cur costume_status;
begin
  select * into cur from costume_status where code = p_code for update;
  insert into costume_status (code, is_out, rental_id) values (p_code, p_out, coalesce(p_rental, ''))
    on conflict (code) do update set is_out = excluded.is_out, rental_id = excluded.rental_id;
  if p_out and cur.is_out and cur.rental_id <> coalesce(p_rental, '') then
    return 'conflict';
  end if;
  return 'ok';
end $$;

-- ===== สิทธิ์ (RLS) =====
alter table public.shop_state enable row level security;
alter table public.orders enable row level security;
alter table public.costume_status enable row level security;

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

drop policy if exists "anyone reads costume status" on public.costume_status;
create policy "anyone reads costume status" on public.costume_status for select to anon, authenticated using (true);
drop policy if exists "shop writes costume status" on public.costume_status;
create policy "shop writes costume status" on public.costume_status for all to authenticated using (true) with check (true);

grant select on public.shop_state to anon, authenticated;
grant update on public.shop_state to authenticated;
grant insert on public.orders to anon, authenticated;
grant select, update on public.orders to authenticated;
grant select on public.costume_status to anon, authenticated;
grant insert, update, delete on public.costume_status to authenticated;
revoke all on function public.set_costume(text, boolean, text) from public, anon;
grant execute on function public.set_costume(text, boolean, text) to authenticated;
grant execute on function public.order_status(uuid) to anon, authenticated;

-- ลบออเดอร์เก่าเกิน 30 วัน (รันเองได้ถ้าอยากเคลียร์)
-- delete from public.orders where created_at < now() - interval '30 days';
