-- KAMPUSLINK FILE 66 ROLLBACK. Switches the push test off without any DROP (house rule).
-- After this, the Worker test endpoints answer an error and nothing is sent. Normal pushes are not touched.
revoke all on function public.push_test_targets(uuid, text) from public, anon, authenticated, service_role;
delete from public.kl_push_testers;
