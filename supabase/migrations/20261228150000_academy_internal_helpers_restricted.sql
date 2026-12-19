-- Tutorlage Academy, D21: two internal helpers stop being callable by every signed-in user (PM line 215 step 4; finding in the 18 Dec migrations review). Not applied by this commit.
--
-- academy_switch(text) and academy_gate_readiness() were granted to "authenticated", so a student, a parent or any tutor could read an Academy switch or the list of what
-- is still missing before the gate can go ON (for example "no pedagogical reviewer who passed the benchmark set"). Neither is called by the apps (nothing under src/ or admin/src
-- names them); every caller in the database is a security definer function, which keeps working because its owner still has execute. After this file, only service_role
-- (and the functions' owner, through those definer functions) can run them. The admin screen reads the same facts through admin_academy_overview(), unchanged.
-- Changes no table, no setting, no level. UNDO: grant execute on function public.academy_switch(text), public.academy_gate_readiness() to authenticated;

revoke execute on function public.academy_switch(text) from public, anon, authenticated;
revoke execute on function public.academy_gate_readiness() from public, anon, authenticated;
grant execute on function public.academy_switch(text) to service_role;
grant execute on function public.academy_gate_readiness() to service_role;

-- Found by the D21 inventory test: the D20 audit trigger function was executable by everyone (the default for a new function). It only raises an error, so nothing leaked,
-- but a trigger function has no business being callable. Same rule as the other Academy trigger functions.
revoke all on function public.academy_evaluator_audit_append_only() from public, anon, authenticated, service_role;
