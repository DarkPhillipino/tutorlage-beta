-- COMMISSION LADDER F (Economist report of 30 Nov 2026, part C2; the CEO: "apply his changes and advice", 30 Nov). APPLIED TO PRODUCTION on 30 Nov 2026
-- 19:33 by the PM, recorded there as 20261130193500. This file is the same change, so that a new database gets it too. It does nothing where the new rates are
-- already in place, and stops without changing anything where the rates are neither the old nor the new ones.
-- Lessons already booked keep the rate stored on them.
-- Rollback: Drake/programmer/rollbacks/20261130193500_commission_ladder_f_ROLLBACK.sql
do $$
declare
  v_now text := (select string_agg(id || '=' || commission_rate_pct, ',' order by max_allowed_rate) from public.sub_tier_definitions);
begin
  if v_now = '1A=30.00,1B=28.00,1C=26.00,1D=24.00,2A=22.50,2B=20.75,2C=19.00,2D=17.50,3A=16.50,3B=15.50,3C=14.50,3D=13.75,4A=13.25,4B=12.75,4C=12.25,4D=10.00' then
    return;
  end if;
  if v_now is distinct from '1A=30.00,1B=30.00,1C=30.00,1D=30.00,2A=28.00,2B=27.00,2C=26.00,2D=25.00,3A=23.00,3B=22.00,3C=21.00,3D=20.00,4A=19.00,4B=18.00,4C=16.50,4D=13.00' then
    raise exception 'commission_ladder_f: the rates are not the ones expected';
  end if;
  update public.sub_tier_definitions s set commission_rate_pct = v.pct
    from (values ('1A', 30.00), ('1B', 28.00), ('1C', 26.00), ('1D', 24.00), ('2A', 22.50), ('2B', 20.75), ('2C', 19.00), ('2D', 17.50),
                 ('3A', 16.50), ('3B', 15.50), ('3C', 14.50), ('3D', 13.75), ('4A', 13.25), ('4B', 12.75), ('4C', 12.25), ('4D', 10.00)) as v(id, pct)
   where s.id = v.id;
end $$;
