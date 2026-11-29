// Real PostgreSQL semantics in an isolated, in-memory database. No live service access.
import { verifyInvitations } from './group-invitations.mjs';
import { verifySocial } from './social-database.mjs';
import { readFile, readdir } from 'node:fs/promises';
const { PGlite } = await import(process.env.FOCUSFIX_PGLITE_MODULE || '@electric-sql/pglite');
const db = new PGlite();
try {
  await db.exec(`
    create role anon; create role authenticated;
    create schema auth; create schema storage;
    create table auth.users (id uuid primary key, email text);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
    $$;
    grant usage on schema public,auth,storage to anon,authenticated;
    grant execute on function auth.uid() to anon,authenticated;
    create table storage.buckets (id text primary key, name text, public boolean,
      file_size_limit bigint, allowed_mime_types text[]);
    create table storage.objects (id uuid default gen_random_uuid() primary key,
      bucket_id text references storage.buckets(id), name text, unique(bucket_id,name));
    alter table storage.objects enable row level security;
    grant select,insert,update,delete on storage.objects to authenticated;
    create function storage.foldername(name text) returns text[] language sql immutable as $$
      select (string_to_array(name,'/'))[1:array_length(string_to_array(name,'/'),1)-1];
    $$;
  `);
  for (const file of (await readdir(new URL('../migrations/', import.meta.url))).filter(name => name.endsWith('.sql')).sort()) {
    if (file === '202611260003_reconcile_only_changed_work_days.sql') {
      // Production's older helper was pasted without indentation. Replay that
      // format so migration guards cannot depend on the source file's spaces.
      const { rows } = await db.query("select pg_get_functiondef('public.sync_declared_work(jsonb,text)'::regprocedure) definition");
      const unindented = rows[0].definition.replace(/^[ \t]+/gm, '');
      const compactTail = unindented.replace(/(ack:=ack \|\| jsonb_build_array\(jsonb_build_object\('segmentID',sid,'revision',rev\)\);)\s+end loop;/g, '$1 end loop;');
      await db.exec(compactTail);
    }
    await db.exec(await readFile(new URL(`../migrations/${file}`, import.meta.url), 'utf8'));
  }
  await db.exec(await readFile(new URL('development-sharing.sql', import.meta.url), 'utf8'));
  console.log('Product-development consent, approval, storage isolation and deletion gates passed.');
  await db.exec(await readFile(new URL('consent-access.sql', import.meta.url), 'utf8'));
  await verifySocial(db);
  await verifyInvitations(db);
  await db.exec(await readFile(new URL('group-invitations-live.sql', import.meta.url), 'utf8'));
  console.log('Rollback-only invitation, admin and habit verification passed locally.');
  await db.exec(await readFile(new URL('work-streaks.sql', import.meta.url), 'utf8'));
  await db.exec(await readFile(new URL('account-streaks.sql', import.meta.url), 'utf8'));
  await db.exec(await readFile(new URL('account-streaks-live.sql', import.meta.url), 'utf8'));
  console.log('Account streak carryover, shared caches, ranks and privacy passed.');
  console.log('Current work streaks: decay, freezes, thaw, weekends, month boundary, inactive member ranks and private helpers passed.');
  await db.exec(await readFile(new URL('group-capacity.sql', import.meta.url), 'utf8'));
  console.log('49/50/51-person group boundaries passed, including the creator.');
  await db.exec(await readFile(new URL('social-live.sql', import.meta.url), 'utf8'));
  console.log('Rollback-only live verification script passed locally.');
  await db.exec(await readFile(new URL('declared-work-live.sql', import.meta.url), 'utf8'));
  console.log('Declared-work replacement and optional group-photo checks passed.');
  await db.exec(await readFile(new URL('compact-sync.sql', import.meta.url), 'utf8'));
  console.log('Compact sync: atomic writes, deltas, cursor recovery, photo versions, cache invalidation and privacy passed.');
  console.log('PostgreSQL: migrations, RLS, consent versions, withdrawal, deletion, cohort cap and account deletion passed.');
} finally { await db.close(); }
