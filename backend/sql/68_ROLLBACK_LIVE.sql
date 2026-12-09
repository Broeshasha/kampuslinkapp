-- KAMPUSLINK FILE 68 ROLLBACK. No DROP, no delete (house rule). Switches Live's Supabase side off:
-- the Worker can no longer check players or write results; the app can no longer read Live rows.
-- Tables and any results already written stay (history). XP already granted stays (it was earned).
revoke all on function public.live_player(uuid) from public, anon, authenticated, service_role;
revoke all on function public.live_finish(text, int, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.live_week_finish(text, jsonb, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.get_live_profile() from public, anon, authenticated, service_role;
