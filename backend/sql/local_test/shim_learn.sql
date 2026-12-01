-- LOCAL TEST ONLY (throw-away Postgres): minimal learn_* tables for submit_answer / complete_lesson. Never on Supabase.
create table public.learn_lessons (id bigint primary key, module_id bigint not null, status text not null default 'published',
  position int not null default 0);
create table public.learn_questions (id bigint primary key, lesson_id bigint not null references public.learn_lessons(id),
  correct_index int not null);
create table public.learn_cards (id bigint primary key, lesson_id bigint not null references public.learn_lessons(id));
create table public.learn_quiz_attempts (id bigint generated always as identity primary key, user_id uuid not null,
  lesson_id bigint, question_id bigint, chosen_index int, is_correct boolean, created_at timestamptz not null default now());
create table public.learn_card_progress (user_id uuid not null, card_id bigint not null, box int, due_at timestamptz,
  last_reviewed_at timestamptz, reps int default 0, lapses int default 0, primary key (user_id, card_id));
create table public.learn_lesson_progress (user_id uuid not null, lesson_id bigint not null, score int,
  completed_at timestamptz, primary key (user_id, lesson_id));
create or replace function public.user_in_module(p bigint) returns boolean language sql stable as $$ select true $$;
grant execute on function public.user_in_module(bigint) to authenticated;
insert into public.learn_lessons values (1, 3001, 'published', 1), (2, 3001, 'published', 2);
insert into public.learn_questions values (11, 1, 0), (12, 1, 2);
insert into public.learn_cards values (101, 1);
insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
values ('00000000-0000-0000-0000-000000000001', 1, 12, 0, false, now() - interval '3 days');
