-- LOCAL ONLY: stands in for the production trigger trg_bump_sets_version on learn_practice (its real text is not in the repo)
create or replace function public.trg_bump_sets_version() returns trigger language plpgsql security definer set search_path = public as $$ begin
  insert into public.module_content_versions (module_id, version, updated_at) values (coalesce(new.module_id, old.module_id), 1, now())
  on conflict (module_id) do update set version = public.module_content_versions.version + 1, updated_at = now(); return null; end $$;
drop trigger if exists trg_bump_version on public.learn_practice;
create trigger trg_bump_version after insert or update or delete on public.learn_practice for each row execute function public.trg_bump_sets_version();
