-- Run after deployment in the SQL editor. All synthetic fixtures roll back.
begin;
do $$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid(); other_group uuid:=gen_random_uuid(); invite_code text;
 today date:=(now() at time zone 'UTC')::date; answer record; state jsonb; before_state jsonb;
 member jsonb; version text;
begin
 insert into auth.users(id,email) values(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid'),(outsider,outsider::text||'@example.invalid');
 insert into public.social_accounts(user_id,timezone,activated_at) values(a,'UTC','2026-10-19'),(b,'UTC','2026-10-19');
 insert into public.social_groups(id,owner,name) values(g,b,'Synthetic carryover verification'),(other_group,b,'Synthetic second group');
 insert into public.social_members(group_id,user_id,joined_at) values(g,b,now()),(other_group,b,now()),(g,a,now());
 insert into public.social_days(user_id,day,seconds,breaks) values(a,'2026-10-19',3600,array['one']),(a,'2026-10-20',3600,array['two']);
 for answer in select * from public.social_group_work_streak(a,g,'2026-10-21T16:00Z')
  union all select * from public.social_group_habit_streak(a,g,'2026-10-21T16:00Z') loop
  if answer.streak is distinct from 2 or answer.frozen is distinct from false then raise exception 'Pre-join streak did not carry'; end if;
 end loop;
 -- Exercise the real create/join/leave RPC boundary and current-day rankings.
 update public.social_accounts set activated_at=(today-1)::timestamp at time zone 'UTC' where user_id in(a,b);
 delete from public.social_days where user_id in(a,b);
 insert into public.social_days(user_id,day,seconds,breaks) values
 (a,today,3600,array['today-a']),(b,today-1,3600,array['yesterday-b']),(b,today,3600,array['today-b']);
 select code into invite_code from public.social_groups where id=other_group;
 perform set_config('request.jwt.claim.sub',a::text,true);
 state:=public.social_state('join',jsonb_build_object('timezone','UTC','code',invite_code));
 if state ? 'error' or jsonb_array_length(state->'groups') is distinct from 2 then raise exception 'Joining second group failed'; end if;
 for member in select m from jsonb_array_elements(state->'groups') grp cross join lateral jsonb_array_elements(grp->'members') m where m->>'id'=a::text loop
  if (member->>'workStreak')::int is distinct from 1 or (member->>'habitsStreak')::int is distinct from 1
   or (member->>'workStreakRank')::int is distinct from 2 then raise exception 'Shared streak or group rank failed'; end if;
 end loop;
 perform public.social_state('leave',jsonb_build_object('timezone','UTC','group',other_group));
 select * into answer from public.social_group_work_streak(a,other_group,now());
 if answer.streak is distinct from 0 then raise exception 'Former member retained access'; end if;
 state:=public.social_state('join',jsonb_build_object('timezone','UTC','code',invite_code));
 select m into member from jsonb_array_elements(state->'groups') grp cross join lateral jsonb_array_elements(grp->'members') m where grp->>'id'=other_group::text and m->>'id'=a::text;
 if (member->>'workStreak')::int is distinct from 1 or (member->>'habitsStreak')::int is distinct from 1 then raise exception 'Rejoining reset account streaks'; end if;
 before_state:=public.social_state('sync','{"timezone":"UTC","syncVersion":2,"includeGroups":true}');
 state:=public.social_state('sync',jsonb_build_object('timezone','UTC','syncVersion',2,'includeGroups',true,
  'progressRevision',before_state->'progressRevision','groupVersion',before_state->>'groupVersion',
  'progressMetadataVersion',before_state->>'progressMetadataVersion'));
 if state->>'groupsIncluded' is distinct from 'false' or state->'progress'->'days' is distinct from '{}'::jsonb then raise exception 'Unchanged compact sync failed'; end if;
 version:=state->>'groupVersion';
 update public.social_days set seconds=0,breaks='{}' where user_id=b;
 state:=public.social_state('sync',jsonb_build_object('timezone','UTC','syncVersion',2,'includeGroups',true,'groupVersion',version));
 if state->>'groupsIncluded' is distinct from 'true' or state->>'groupVersion'=version then raise exception 'Other member correction remained stale'; end if;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 state:=public.social_state('sync','{"timezone":"UTC","syncVersion":2,"includeGroups":true}');
 if state->'groups' is distinct from '[]'::jsonb then raise exception 'Outsider saw group progress'; end if;
 if has_function_privilege('authenticated','public.social_account_streak(uuid,timestamptz,text)','execute')
 or has_table_privilege('authenticated','public.social_streak_cache','select') then raise exception 'Private account helpers exposed'; end if;
 perform set_config('focusfix.account_streak_live_checks','passed',true);
end $$;
select current_setting('focusfix.account_streak_live_checks',true)='passed' as account_streak_live_checks_passed;
rollback;
