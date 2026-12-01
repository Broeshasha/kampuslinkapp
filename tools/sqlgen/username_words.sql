-- Word lists for 89 (server only). Usernames: a-z 0-9 _ . only, so every word is in latin letters.
create table if not exists public.kl_bad_words (
  word  text primary key check (word ~ '^[a-z0-9@]{2,20}$'),
  match text not null default 'contains' check (match in ('contains', 'token')),
  why   text not null default 'rude' check (why in ('rude', 'hate', 'sexual', 'religion', 'reserved', 'drugs'))
);
alter table public.kl_bad_words enable row level security;
revoke all on public.kl_bad_words from anon, authenticated;

-- "contains": refused anywhere in the name. "token": refused only as a whole part between _ and . (trailing digits
-- ignored), because it is also a piece of normal words. Add rows any time: insert into kl_bad_words ...
insert into public.kl_bad_words (word, match, why) values
  -- English
  ('fuck', 'contains', 'rude'), ('fuk', 'contains', 'rude'), ('shit', 'contains', 'rude'), ('bitch', 'contains', 'rude'),
  ('cunt', 'contains', 'rude'), ('asshole', 'contains', 'rude'), ('dick', 'token', 'sexual'), ('cock', 'token', 'sexual'),
  ('pussy', 'contains', 'sexual'), ('porn', 'contains', 'sexual'), ('sex', 'token', 'sexual'), ('sexy', 'contains', 'sexual'),
  ('slut', 'contains', 'sexual'), ('whore', 'contains', 'sexual'), ('rape', 'token', 'sexual'), ('rapist', 'token', 'sexual'),
  ('nigg', 'contains', 'hate'), ('nazi', 'contains', 'hate'), ('hitler', 'contains', 'hate'), ('kkk', 'contains', 'hate'),
  ('fag', 'token', 'hate'), ('faggot', 'contains', 'hate'), ('retard', 'contains', 'hate'), ('isis', 'token', 'hate'),
  ('daesh', 'contains', 'hate'), ('weed', 'token', 'drugs'), ('cocaine', 'contains', 'drugs'), ('drug', 'token', 'drugs'),
  -- French
  ('pute', 'contains', 'rude'), ('putain', 'contains', 'rude'), ('salope', 'contains', 'sexual'), ('connard', 'contains', 'rude'),
  ('connasse', 'contains', 'rude'), ('encule', 'contains', 'rude'), ('merde', 'contains', 'rude'), ('bite', 'token', 'sexual'),
  ('couille', 'contains', 'rude'), ('nique', 'contains', 'rude'), ('niquer', 'contains', 'rude'), ('ntm', 'token', 'rude'),
  ('fdp', 'token', 'rude'), ('batard', 'contains', 'rude'), ('pd', 'token', 'hate'), ('bouffon', 'contains', 'rude'),
  ('chienne', 'contains', 'rude'), ('branleur', 'contains', 'rude'), ('suce', 'token', 'sexual'), ('bordel', 'contains', 'rude'),
  -- Darija in latin letters (arabizi: 3, 7, 9 are letters)
  ('zebi', 'contains', 'sexual'), ('zabi', 'contains', 'sexual'), ('zeb', 'token', 'sexual'), ('zab', 'token', 'sexual'),
  ('nik', 'token', 'rude'), ('nikmok', 'contains', 'rude'), ('nikomok', 'contains', 'rude'), ('nikmouk', 'contains', 'rude'),
  ('qahba', 'contains', 'rude'), ('9ahba', 'contains', 'rude'), ('kahba', 'contains', 'rude'), ('9a7ba', 'contains', 'rude'),
  ('qa7ba', 'contains', 'rude'), ('t9ahbin', 'contains', 'rude'), ('tqahbin', 'contains', 'rude'), ('tabon', 'contains', 'sexual'),
  ('taboun', 'contains', 'sexual'), ('tabboun', 'contains', 'sexual'), ('zamel', 'contains', 'hate'), ('zemel', 'contains', 'hate'),
  ('zemla', 'contains', 'hate'), ('mnayek', 'contains', 'rude'), ('nayek', 'contains', 'rude'), ('3asba', 'contains', 'rude'),
  ('kelb', 'token', 'rude'), ('hmar', 'token', 'rude'), ('7mar', 'token', 'rude'), ('khra', 'token', 'rude'), ('5ra', 'token', 'rude'),
  -- religion (no religious names used as a joke) and names of the app staff roles (reserved)
  ('allah', 'contains', 'religion'), ('rasoul', 'contains', 'religion'), ('rassoul', 'contains', 'religion'),
  ('nabi', 'token', 'religion'), ('quran', 'contains', 'religion'), ('coran', 'contains', 'religion'),
  ('admin', 'contains', 'reserved'), ('moderat', 'contains', 'reserved'), ('support', 'contains', 'reserved'),
  ('fhemt', 'contains', 'reserved'), ('kampus', 'contains', 'reserved'), ('official', 'contains', 'reserved'),
  ('officiel', 'contains', 'reserved'), ('ministere', 'contains', 'reserved'), ('onec', 'token', 'reserved'),
  ('bot', 'token', 'reserved'), ('robot', 'token', 'reserved')
on conflict (word) do nothing;

-- Neutral words for suggest_usernames(): science and nature things, never a person's name.
create table if not exists public.kl_username_words (
  w    text primary key check (w ~ '^[a-z]{3,9}$'),
  kind text not null check (kind in ('adj', 'noun'))
);
alter table public.kl_username_words enable row level security;
revoke all on public.kl_username_words from anon, authenticated;
insert into public.kl_username_words (w, kind) values
  ('swift', 'adj'), ('bright', 'adj'), ('calm', 'adj'), ('bold', 'adj'), ('brave', 'adj'), ('clever', 'adj'),
  ('cosmic', 'adj'), ('golden', 'adj'), ('lunar', 'adj'), ('solar', 'adj'), ('rapid', 'adj'), ('sharp', 'adj'),
  ('silent', 'adj'), ('steady', 'adj'), ('quick', 'adj'), ('keen', 'adj'), ('blue', 'adj'), ('green', 'adj'),
  ('polar', 'adj'), ('stellar', 'adj'), ('wild', 'adj'), ('smart', 'adj'), ('fresh', 'adj'), ('prime', 'adj'),
  ('atom', 'noun'), ('orbit', 'noun'), ('comet', 'noun'), ('prism', 'noun'), ('vector', 'noun'), ('delta', 'noun'),
  ('sigma', 'noun'), ('quark', 'noun'), ('photon', 'noun'), ('nebula', 'noun'), ('cosmos', 'noun'), ('pixel', 'noun'),
  ('cipher', 'noun'), ('fractal', 'noun'), ('helix', 'noun'), ('laser', 'noun'), ('magnet', 'noun'), ('neuron', 'noun'),
  ('pulsar', 'noun'), ('radar', 'noun'), ('spark', 'noun'), ('cedar', 'noun'), ('falcon', 'noun'), ('dune', 'noun'),
  ('oasis', 'noun'), ('atlas', 'noun'), ('summit', 'noun'), ('river', 'noun'), ('meteor', 'noun'), ('crystal', 'noun'),
  ('vertex', 'noun'), ('matrix', 'noun'), ('proton', 'noun'), ('enzyme', 'noun'), ('genome', 'noun'), ('fossil', 'noun'),
  ('glacier', 'noun'), ('canyon', 'noun'), ('compass', 'noun'), ('rocket', 'noun'), ('domino', 'noun'), ('origami', 'noun')
on conflict (w) do nothing;
