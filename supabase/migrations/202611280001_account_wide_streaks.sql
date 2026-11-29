-- Streaks belong to an account, not a membership. Existing daily summaries are
-- authoritative; guest history and legacy per-membership points are unchanged.
create function public.social_account_streak(member_id uuid,as_of timestamptz,selected_metric text)
returns table(streak integer,frozen boolean)
language plpgsql stable set search_path='' as $$
declare
 zone text; activation timestamptz; today date; d date; month_key text:='';
 used integer:=0; last_frozen date; qualified boolean;
begin
 if selected_metric not in ('work','habits') or selected_metric is null then
  raise exception 'Unknown streak metric';
 end if;
 select timezone,activated_at into zone,activation from public.social_accounts where user_id=member_id;
 streak:=0; frozen:=false;
 if activation is null then return next; return; end if;
 today:=(as_of at time zone zone)::date;
 d:=(activation at time zone zone)::date;
 while d<=today loop
  if month_key<>to_char(d,'YYYY-MM') then used:=0; month_key:=to_char(d,'YYYY-MM'); end if;
  select case when selected_metric='work' then s.seconds>=3600 else cardinality(s.breaks)>0 end
   into qualified from public.social_days s where s.user_id=member_id and s.day=d;
  if coalesce(qualified,false) then streak:=streak+1; frozen:=false;
  elsif extract(isodow from d)<=5 and d<today then
   if streak>0 and (last_frozen is null or last_frozen<>d-1) and used<3 then
    used:=used+1; last_frozen:=d; frozen:=true;
   else streak:=0; frozen:=false;
   end if;
  end if;
  d:=d+1;
 end loop;
 return next;
end;
$$;
revoke all on function public.social_account_streak(uuid,timestamptz,text) from public,anon,authenticated;

-- Replace only derived state. Keep the cache name and private helper signatures
-- so legacy RPC wrappers continue to work without changing the client wire format.
drop trigger social_day_streak_cache on public.social_member_days;
drop trigger social_membership_streak_cache on public.social_members;
drop function public.invalidate_social_streak_cache();
drop table public.social_streak_cache;
create table public.social_streak_cache (
 user_id uuid not null references public.social_accounts on delete cascade,
 metric text not null check(metric in ('work','habits')),
 scoring_day date not null,scoring_timezone text not null,account_started_at timestamptz not null,
 streak integer not null,frozen boolean not null,
 primary key(user_id,metric)
);
alter table public.social_streak_cache enable row level security;
revoke all on public.social_streak_cache from public,anon,authenticated;

create function public.invalidate_social_streak_cache() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if TG_OP='UPDATE' and new is not distinct from old then return new; end if;
 if TG_OP<>'INSERT' then delete from public.social_streak_cache where user_id=old.user_id; end if;
 if TG_OP<>'DELETE' then
  delete from public.social_streak_cache where user_id=new.user_id;
  return new;
 end if;
 return old;
end;
$$;
revoke all on function public.invalidate_social_streak_cache() from public,anon,authenticated;
create trigger social_day_streak_cache after insert or update or delete on public.social_days
 for each row execute function public.invalidate_social_streak_cache();
create trigger social_account_streak_cache after update of timezone,activated_at on public.social_accounts
 for each row execute function public.invalidate_social_streak_cache();

create or replace function public.social_cached_streak(member_id uuid,selected_group uuid,as_of timestamptz,selected_metric text)
returns table(streak integer,frozen boolean)
language plpgsql volatile set search_path='' as $$
declare zone text; activation timestamptz; today date; cached public.social_streak_cache;
 result_streak integer; result_frozen boolean;
begin
 if selected_metric not in ('work','habits') or selected_metric is null then raise exception 'Unknown streak metric'; end if;
 -- Membership still gates every group lookup, including a cache hit.
 select a.timezone,a.activated_at into zone,activation from public.social_accounts a
 where a.user_id=member_id and exists
  (select 1 from public.social_members m where m.user_id=member_id and m.group_id=selected_group);
 if activation is null then return query select 0,false; return; end if;
 today:=(as_of at time zone zone)::date;
 select * into cached from public.social_streak_cache c where c.user_id=member_id and c.metric=selected_metric;
 if found and cached.scoring_day=today and cached.scoring_timezone=zone and cached.account_started_at=activation then
  return query select cached.streak,cached.frozen; return;
 end if;
 select s.streak,s.frozen into result_streak,result_frozen from public.social_account_streak(member_id,as_of,selected_metric) s;
 insert into public.social_streak_cache values(member_id,selected_metric,today,zone,activation,result_streak,result_frozen)
 on conflict(user_id,metric) do update set scoring_day=excluded.scoring_day,
  scoring_timezone=excluded.scoring_timezone,account_started_at=excluded.account_started_at,
  streak=excluded.streak,frozen=excluded.frozen;
 return query select result_streak,result_frozen;
end;
$$;

-- Reference helpers use the same account algorithm and membership boundary.
create or replace function public.social_group_work_streak_uncached(member_id uuid,selected_group uuid,as_of timestamptz)
returns table(streak integer,frozen boolean) language sql stable set search_path='' as $$
 select s.streak,s.frozen from public.social_account_streak(member_id,as_of,'work') s
 where exists(select 1 from public.social_members where group_id=selected_group and user_id=member_id)
 union all select 0,false where not exists
  (select 1 from public.social_members where group_id=selected_group and user_id=member_id);
$$;
create or replace function public.social_group_habit_streak_uncached(member_id uuid,selected_group uuid,as_of timestamptz)
returns table(streak integer,frozen boolean) language sql stable set search_path='' as $$
 select s.streak,s.frozen from public.social_account_streak(member_id,as_of,'habits') s
 where exists(select 1 from public.social_members where group_id=selected_group and user_id=member_id)
 union all select 0,false where not exists
  (select 1 from public.social_members where group_id=selected_group and user_id=member_id);
$$;
revoke all on function public.social_cached_streak(uuid,uuid,timestamptz,text),
 public.social_group_work_streak_uncached(uuid,uuid,timestamptz),
 public.social_group_habit_streak_uncached(uuid,uuid,timestamptz) from public,anon,authenticated;
