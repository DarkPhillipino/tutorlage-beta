-- THE TEACHING PAGE (CEO, 30 Nov 2026; PM line 122). NOT APPLIED to production. Apply once the site with the Teaching page is live.
-- The notice that a public page went live named the Teach screen; the switch is now on the Teaching page. Only the words change.
do $patch$
declare
  v_def text := replace(pg_get_functiondef('public.tutor_public_page_on_verified()'::regprocedure), E'\r\n', E'\n');
  v_old constant text := 'You can switch it off any time on your Teach screen.';
  v_new constant text := 'You can switch it off any time on your Teaching page.';
begin
  if position(v_new in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'teaching_page_wording: tutor_public_page_on_verified: expected the old sentence once';
  end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;
