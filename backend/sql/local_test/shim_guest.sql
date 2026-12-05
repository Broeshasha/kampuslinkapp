-- LOCAL TEST ONLY: the tables 93 guards (minimal columns). Never on Supabase.
create table if not exists public.module_chat_messages (id serial, user_id uuid, body text);
create table if not exists public.learn_card_comments (id serial, user_id uuid, body text);
create table if not exists public.study_resources (id serial, uploader_id uuid, title text);
create table if not exists public.kl_story_post_reports (post_id uuid, user_id uuid);
