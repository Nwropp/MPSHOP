-- 019 — ยกเพดานส่วนลดจาก 20% เป็น 100%
-- เดิมเพดานส่วนลดของร้าน (finance_config.max_discount_pct) และส่วนลด VIP (vip_tiers.discount_pct)
-- ถูกจำกัดไว้ที่ 0–20 ทั้งที่ฐานข้อมูลและหน้าเว็บ ทำให้ตั้งส่วนลดเกิน 20% ไม่ได้
-- migration นี้เปิดให้ใช้ได้ถึง 100% (100% = ออเดอร์ฟรี) โดยยังบังคับเพดานที่ฐานข้อมูลเหมือนเดิม
-- สถานะ: apply กับโปรเจกต์ jhntnqqnurljeugujitu แล้ว

-- 1) เพดานส่วนลดของร้าน
alter table public.finance_config
  drop constraint if exists finance_config_max_discount_pct_check,
  add constraint finance_config_max_discount_pct_check
  check (max_discount_pct >= 0 and max_discount_pct <= 100);

-- 2) ส่วนลดสมาชิก VIP
alter table public.vip_tiers
  drop constraint if exists vip_tiers_discount_pct_check,
  add constraint vip_tiers_discount_pct_check
  check (discount_pct >= 0 and discount_pct <= 100);

-- 3) ฟังก์ชันที่เจ้าของใช้ตั้งเพดาน (เดิมปฏิเสธค่าที่มากกว่า 20)
create or replace function public.owner_set_finance_config(p_team_pct integer, p_max_discount_pct integer, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.is_owner() then raise exception 'forbidden'; end if;
  if p_team_pct is null or p_team_pct < 0 or p_team_pct > 100 then raise exception 'invalid_team_pct'; end if;
  if p_max_discount_pct is null or p_max_discount_pct < 0 or p_max_discount_pct > 100 then raise exception 'invalid_discount_cap'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required'; end if;
  perform set_config('app.audit_reason', trim(p_reason), true);
  update public.finance_config set team_pct = p_team_pct, owner_pct = 100 - p_team_pct, max_discount_pct = p_max_discount_pct,
         updated_at = now(), updated_by = auth.uid() where id = 1;
  perform set_config('app.audit_reason', '', true);
  return (select to_jsonb(f) from public.finance_config f where id = 1);
end $function$;

-- 4) เปิดเพดานปัจจุบันเป็น 100% (เดิม 20%)
do $$
begin
  perform set_config('app.audit_reason', 'ยกเพดานส่วนลดเป็น 100% ตามคำขอเจ้าของร้าน', true);
  update public.finance_config set max_discount_pct = 100, updated_at = now() where id = 1 and max_discount_pct < 100;
  perform set_config('app.audit_reason', '', true);
end $$;

-- หมายเหตุ: โปรโมชั่น/คูปอง/ของรางวัลชนิดเปอร์เซ็นต์ยังถูกจำกัดที่ 100% ตาม constraint เดิม
-- (value > 100 ไม่ทำให้ได้ส่วนลดเกินยอดอยู่แล้ว เพราะ promo_eval/_coupon_eval และ place_order clamp ไว้)
