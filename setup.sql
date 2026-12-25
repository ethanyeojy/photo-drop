-- Drop (photo & video sharing) — run ONCE in Supabase: SQL Editor -> New query -> paste -> Run.
-- Files are encrypted in the browser with the box password before upload, so storage only holds
-- unreadable blobs. Boxes (and everything in them) expire 7 days after they are created.

insert into storage.buckets (id, name, public, file_size_limit)
values ('drop', 'drop', false, 52428800)
on conflict (id) do nothing;

-- true when a box folder is older than 7 days (or, for stray files with no box, when the file is)
create or replace function public.drop_expired(folder text, made timestamptz) returns boolean
 language sql stable security definer set search_path = public, storage as $$
  select coalesce(
    (select o.created_at < now() - interval '7 days' from storage.objects o
      where o.bucket_id = 'drop' and o.name = folder || '/box' limit 1),
    made < now() - interval '7 days')
$$;

-- names of expired objects; the site deletes these whenever someone opens it
create or replace function public.drop_sweep() returns setof text
 language sql stable security definer set search_path = public, storage as $$
  select o.name from storage.objects o
   where o.bucket_id = 'drop' and public.drop_expired(split_part(o.name, '/', 1), o.created_at)
   order by (o.name like '%/box'), o.name
   limit 1000
$$;

grant execute on function public.drop_expired(text, timestamptz), public.drop_sweep() to anon, authenticated;

drop policy if exists "drop read"  on storage.objects;
drop policy if exists "drop add"   on storage.objects;
drop policy if exists "drop sweep" on storage.objects;

create policy "drop read" on storage.objects for select to anon
  using (bucket_id = 'drop');
create policy "drop add" on storage.objects for insert to anon
  with check (bucket_id = 'drop' and not public.drop_expired(split_part(name, '/', 1), now()));
create policy "drop sweep" on storage.objects for delete to anon
  using (bucket_id = 'drop' and public.drop_expired(split_part(name, '/', 1), created_at));
