// ตั้งค่าระบบออนไลน์ (Supabase) มี 2 ไฟล์ค่าเดียวกัน: sync-config.js (แอป POS) และ menu/sync-config.js (หน้าเมนูลูกค้า)
// แก้ต้องแก้ทั้งสองไฟล์ เพราะเว็บเมนู (pages.dev) ใช้แค่โฟลเดอร์ menu/
// ใส่ Project URL และ Publishable key (หรือ anon public key) ของ Supabase
// ทั้งสองค่านี้เปิดเผยได้ ห้ามใส่ secret / service_role key เด็ดขาด
// ถ้าเว้นว่าง: POS และเมนูทำงานแบบเดิม (ไม่ส่งออเดอร์ ไม่ซิงก์)
window.SUANBUAY_SYNC = {
  url: 'https://ozxnczmcxfkzcxehxbbl.supabase.co',
  key: 'sb_publishable_61mNtr7sdU8Lz14plyoQ3w_bbfnj3QS'
};
