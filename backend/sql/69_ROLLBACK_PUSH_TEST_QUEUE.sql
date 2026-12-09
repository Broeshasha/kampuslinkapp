-- KAMPUSLINK FILE 69 ROLLBACK. No DROP (house rule): the Worker can no longer read test requests,
-- open requests are closed. Normal pushes are not touched.
revoke all on function public.push_test_due() from public, anon, authenticated, service_role;
revoke all on function public.push_test_done(bigint[], text) from public, anon, authenticated, service_role;
update public.kl_push_test_requests set picked_at = now(), result = 'closed by rollback 69' where picked_at is null;
