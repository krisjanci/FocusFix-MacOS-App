-- Account history is shared consistently, but only current members are visible.
begin;
do $$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 first_group uuid:=gen_random_uuid(); second_group uuid:=gen_random_uuid();
 answer record; snapshot jsonb; member jsonb; day date:=(now() at time zone 'UTC')::date;
 version text;
begin
 insert into auth.users(id,email) values(a,'carry-a@example.invalid'),(b,'carry-b@example.invalid'),(outsider,'carry-out@example.invalid');
 insert into public.social_accounts(user_id,timezone,activated_at)
 values(a,'UTC','2026-10-19'),(b,'UTC','2026-10-19');
 insert into public.social_days(user_id,day,seconds,breaks) values
 (a,'2026-10-18',3600,array['pre-activation']),
 (a,'2026-10-19',3600,array['one']),(a,'2026-10-20',3600,array['two']);
 insert into public.social_groups(id,owner,name) values(first_group,a,'First group'),(second_group,b,'Second group');
 insert into public.social_members(group_id,user_id,joined_at) values
 (first_group,a,'2026-10-20T22:00Z'),(second_group,a,'2026-10-21T12:00Z'),(second_group,b,'2026-10-19');
 for answer in
  select * from public.social_group_work_streak(a,first_group,'2026-10-21T16:00Z')
  union all select * from public.social_group_work_streak(a,second_group,'2026-10-21T16:00Z')
  union all select * from public.social_group_habit_streak(a,first_group,'2026-10-21T16:00Z')
  union all select * from public.social_group_habit_streak(a,second_group,'2026-10-21T16:00Z') loop
  if answer.streak is distinct from 2 or answer.frozen is distinct from false then raise exception 'Pre-join history did not carry, or pre-activation history counted'; end if;
 end loop;
 if (select count(*) from public.social_streak_cache where user_id=a)<>2 then raise exception 'Cache duplicated per group'; end if;
 -- Removing membership gates cached reads without destroying account progress.
 delete from public.social_members where group_id=second_group and user_id=a;
 select * into answer from public.social_group_work_streak(a,second_group,'2026-10-21T16:00Z');
 if answer.streak is distinct from 0 or answer.frozen is distinct from false then raise exception 'Removed member retained cached group access'; end if;
 insert into public.social_members(group_id,user_id,joined_at) values(second_group,a,'2026-10-21T15:00Z');
 select * into answer from public.social_group_habit_streak(a,second_group,'2026-10-21T16:00Z');
 if answer.streak is distinct from 2 then raise exception 'Rejoining reset the habit streak'; end if;
 -- Midnight and backdated corrections invalidate both metrics across all groups.
 select * into answer from public.social_group_work_streak(a,first_group,'2026-10-22T00:01Z');
 if answer.streak is distinct from 2 or answer.frozen is distinct from true then raise exception 'Midnight did not protect the missed weekday'; end if;
 insert into public.social_days(user_id,day,seconds,breaks) values(a,'2026-10-21',3600,array['late']);
 if exists(select 1 from public.social_streak_cache where user_id=a) then raise exception 'Account correction kept a stale cache'; end if;
 select * into answer from public.social_group_work_streak(a,second_group,'2026-10-22T00:01Z');
 if answer.streak is distinct from 3 or answer.frozen is distinct from false then raise exception 'Late work did not restore shared streak'; end if;
 select * into answer from public.social_group_habit_streak(a,first_group,'2026-10-22T00:01Z');
 if answer.streak is distinct from 3 or answer.frozen is distinct from false then raise exception 'Late break did not restore shared habit streak'; end if;
 -- Account metadata also invalidates both metrics.
 update public.social_accounts set activated_at='2026-10-20' where user_id=a;
 if exists(select 1 from public.social_streak_cache where user_id=a) then raise exception 'Activation change did not invalidate cache'; end if;
 select * into answer from public.social_group_work_streak(a,first_group,'2026-10-22T00:01Z');
 if answer.streak is distinct from 2 then raise exception 'Activation boundary ignored'; end if;
 update public.social_accounts set timezone='America/New_York' where user_id=a;
 if exists(select 1 from public.social_streak_cache where user_id=a) then raise exception 'Timezone change did not invalidate cache'; end if;
 -- Current RPC snapshots retain shared values, group-specific ranks and deltas.
 update public.social_accounts set timezone='UTC',activated_at=(day-1)::timestamptz where user_id in(a,b);
 delete from public.social_days where user_id in(a,b);
 insert into public.social_days(user_id,day,seconds,breaks) values
 (a,day,3600,array['today-a']),(b,day-1,3600,array['yesterday-b']),(b,day,3600,array['today-b']);
 perform set_config('request.jwt.claim.sub',a::text,true);
 snapshot:=public.social_state('sync','{"syncVersion":2,"timezone":"UTC","includeGroups":true}');
 if jsonb_array_length(snapshot->'groups') is distinct from 2 then raise exception 'RPC omitted a current group'; end if;
 version:=snapshot->>'groupVersion';
 for member in select m from jsonb_array_elements(snapshot->'groups') g
  cross join lateral jsonb_array_elements(g->'members') m where m->>'id'=a::text loop
  if (member->>'workStreak')::int is distinct from 1 or (member->>'habitsStreak')::int is distinct from 1 then raise exception 'RPC lost account streaks'; end if;
 end loop;
 select m into member from jsonb_array_elements(snapshot->'groups') g
  cross join lateral jsonb_array_elements(g->'members') m where g->>'id'=first_group::text and m->>'id'=a::text;
 if (member->>'workStreakRank')::int is distinct from 1 then raise exception 'Solo rank failed'; end if;
 select m into member from jsonb_array_elements(snapshot->'groups') g
  cross join lateral jsonb_array_elements(g->'members') m where g->>'id'=second_group::text and m->>'id'=a::text;
 if (member->>'workStreakRank')::int is distinct from 2 or (member->>'habitsStreakRank')::int is distinct from 2 then raise exception 'Group-specific rank failed'; end if;
 -- Another member's account changes must change the compact group version too.
 update public.social_days set seconds=0,breaks='{}' where user_id=b;
 snapshot:=public.social_state('sync',jsonb_build_object('syncVersion',2,'timezone','UTC','includeGroups',true,'groupVersion',version));
 if snapshot->>'groupsIncluded' is distinct from 'true' or snapshot->>'groupVersion'=version then raise exception 'Shared progress change hidden by compact version'; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 snapshot:=public.social_state('sync','{"syncVersion":2,"timezone":"UTC","includeGroups":true}');
 if snapshot->'groups' is distinct from '[]'::jsonb then raise exception 'Outsider saw shared account streaks'; end if;
 if has_function_privilege('authenticated','public.social_account_streak(uuid,timestamptz,text)','execute')
 or has_table_privilege('authenticated','public.social_streak_cache','select') then raise exception 'Account helpers exposed'; end if;
 delete from auth.users where id=a;
 if exists(select 1 from public.social_streak_cache where user_id=a) then raise exception 'Deletion retained account cache'; end if;
end $$;
rollback;
