-- Хамтдаа: «Нэгнээ нээе» ярианы түр хадгалалт
-- Supabase → SQL Editor дээр бүтнээр нь хуулж "Run" дарна. Дахин ажиллуулахад аюулгүй.
--
-- Нэр, хариулт, мессеж нь хэрэглэгчийн утсан дээр шифрлэгдэж ирдэг. Түлхүүр нь линк дотор байх тул энд хэзээ ч ирэхгүй.
-- Хүснэгтэд сайтаас шууд хүрэх эрхгүй. Зөвхөн доорх функцээр, суудлынхаа нууц тэмдэгтэй хүн орно.

create table if not exists public.ny_rooms (
  id    text primary key check (id ~ '^[0-9a-f]{32}$'),
  at    timestamptz not null default now(),
  seen  timestamptz not null default now(),      -- сүүлийн үйлдэл; 7 хоногийн дараа устна
  rev   int  not null default 1,
  nn    int  not null default 0,
  t0    text not null, t1 text,                  -- хоёр суудлын тэмдгийн sha256
  n0    text not null, n1 text,                  -- шифрлэсэн нэр
  o0    int  not null default 0, o1 int not null default 0,   -- зөвшөөрсөн түвшин: 2 = романтик, 4 = гүн
  k0    text, k1 text                            -- суудалдаа буцаж орох нэг удаагийн тасалбар
);
create index if not exists ny_rooms_seen on public.ny_rooms (seen);

create table if not exists public.ny_items (
  room text not null references public.ny_rooms(id) on delete cascade,
  n    int  not null,
  rev  int  not null,
  at   timestamptz not null default now(),
  k    text not null check (k in ('q','m','s')), -- асуулт, мессеж, системийн мөр
  by   smallint not null,
  q    int,
  b    text,                                     -- шифрлэсэн мессеж
  a0   text, a1 text,                            -- шифрлэсэн хариулт
  r0   text, r1 text,                            -- эможи
  cid  text,
  primary key (room, n)
);
create unique index if not exists ny_items_cid on public.ny_items (room, cid);

-- V3
alter table public.ny_rooms add column if not exists sk int[] not null default '{}';     -- сольсон асуултууд, дахин гарахгүй
alter table public.ny_rooms add column if not exists x0 boolean not null default false;  -- тасалбарыг нөгөө хүн нь авсан эсэх
alter table public.ny_rooms add column if not exists x1 boolean not null default false;

alter table public.ny_rooms enable row level security;
alter table public.ny_items enable row level security;
revoke all on public.ny_rooms, public.ny_items from anon, authenticated;

create or replace function public.ny_hash(t text) returns text language sql immutable set search_path = '' as
$$ select encode(sha256(convert_to(t,'UTF8')),'hex') $$;

create or replace function public.ny_level(r public.ny_rooms, q int) returns boolean language sql immutable set search_path = '' as
$$ select q between 100 and 199 or (q between 200 and 299 and (r.o0 & r.o1 & 2) > 0) or (q between 300 and 399 and (r.o0 & r.o1 & 4) > 0) $$;

-- Нэг суудлаас харагдах байдал. Нөгөө хүний хариулт хоёулаа хариулсны дараа л гарна.
create or replace function public.ny_view(r public.ny_rooms, s int, since int) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('rev',r.rev,'seat',s,'n',jsonb_build_array(r.n0,r.n1),'opt',case s when 0 then r.o0 else r.o1 end,'both',r.o0 & r.o1,'sk',to_jsonb(r.sk),'items',
    coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n',i.n,'v',i.rev,'k',i.k,'by',i.by,'q',i.q,'b',i.b,'at',floor(extract(epoch from i.at)*1000),
      'a',case s when 0 then i.a0 else i.a1 end,
      'od',(case s when 0 then i.a1 else i.a0 end) is not null,
      'o',case when i.a0 is not null and i.a1 is not null then case s when 0 then i.a1 else i.a0 end end,
      'r',case s when 0 then i.r0 else i.r1 end,'ro',case s when 0 then i.r1 else i.r0 end,
      'cid',case when i.by=s then i.cid end)) order by i.n)
      from public.ny_items i where i.room=r.id and i.rev>since),'[]'::jsonb)) $$;

create or replace function public.ny_seat(r public.ny_rooms, p_token text) returns int language sql immutable set search_path = '' as
$$ select case public.ny_hash(p_token) when r.t0 then 0 when r.t1 then 1 end $$;

-- Урьсан хүн эхний асуултдаа хариулаад өрөө нээнэ
create or replace function public.ny_new(p_room text, p_token text, p_name text, p_q int, p_a text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.ny_rooms;
begin
  if p_room is null or p_room !~ '^[0-9a-f]{32}$' or coalesce(length(p_token),0) not between 16 and 64 or coalesce(length(p_name),0) not between 1 and 300
    or coalesce(length(p_a),0) not between 1 and 1800 or p_q is null or p_q not between 100 and 199 then return '{"e":"bad"}'; end if;
  delete from public.ny_rooms where id in (select id from public.ny_rooms where seen < now()-interval '7 days' limit 50);
  select * into r from public.ny_rooms where id=p_room;
  if found then if public.ny_seat(r,p_token)=0 then return public.ny_view(r,0,0); end if; return '{"e":"bad"}'; end if;
  if (select count(*) from public.ny_rooms where at > now()-interval '10 minutes') >= 300 or (select count(*) from public.ny_rooms) >= 30000 then return '{"e":"slow"}'; end if;
  insert into public.ny_rooms(id,t0,n0,nn) values (p_room,public.ny_hash(p_token),p_name,1) returning * into r;
  insert into public.ny_items(room,n,rev,k,by,q,a0) values (p_room,1,1,'q',0,p_q,p_a);
  return public.ny_view(r,0,0);
end $$;

-- Линк нээсэн хүнд: хэн урьсан, ямар асуулт байгаа, суудал сул эсэх
create or replace function public.ny_peek(p_room text, p_ticket text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.ny_rooms;
begin
  select * into r from public.ny_rooms where id=p_room and seen >= now()-interval '7 days';
  if not found then return '{"e":"gone"}'; end if;
  return jsonb_build_object('n',r.n0,'full',r.t1 is not null,'tk',coalesce(p_ticket in (r.k0,r.k1),false),
    'q',(select i.q from public.ny_items i where i.room=r.id and i.k='q' order by i.n limit 1));
end $$;

create or replace function public.ny_join(p_room text, p_token text, p_name text, p_ticket text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.ny_rooms; s int; h text;
begin
  if coalesce(length(p_token),0) not between 16 and 64 then return '{"e":"bad"}'; end if;
  select * into r from public.ny_rooms where id=p_room and seen >= now()-interval '7 days' for update;
  if not found then return '{"e":"gone"}'; end if;
  delete from public.ny_rooms where id in (select id from public.ny_rooms where seen < now()-interval '7 days' limit 50);
  s := public.ny_seat(r,p_token); h := public.ny_hash(p_token);
  if s is not null then return public.ny_view(r,s,0); end if;
  if p_ticket is not null and p_ticket in (r.k0,r.k1) then
    s := case when p_ticket = r.k0 then 0 else 1 end;
    -- Тасалбарыг нөгөө хүн нь авсан бол тэр өөрөө энэ суудалд орж болзошгүй.
    -- Тиймээс хараахан нээгдээгүй хариулт болон ганцаараа өгсөн зөвшөөрлийг арилгана.
    if (case s when 0 then r.x0 else r.x1 end) then
      update public.ny_items x set rev=r.rev+1, a0=case when s=0 then null else x.a0 end, a1=case when s=1 then null else x.a1 end
        where x.room=r.id and x.k='q' and (x.a0 is null) <> (x.a1 is null) and (case s when 0 then x.a0 else x.a1 end) is not null;
      update public.ny_rooms set o0=case when s=0 then o0 & o1 else o0 end, o1=case when s=1 then o1 & o0 else o1 end where id=r.id;
    end if;
    update public.ny_rooms set t0=case when s=0 then h else t0 end, t1=case when s=1 then h else t1 end,
      k0=case when s=0 then null else k0 end, k1=case when s=1 then null else k1 end, rev=rev+1, seen=now() where id=r.id returning * into r;
    return public.ny_view(r,s,0);
  end if;
  if r.t1 is not null then return '{"e":"full"}'; end if;
  if coalesce(length(p_name),0) not between 1 and 300 then return '{"e":"bad"}'; end if;
  update public.ny_rooms set t1=h, n1=p_name, rev=rev+1, seen=now() where id=r.id returning * into r;
  return public.ny_view(r,1,0);
end $$;

create or replace function public.ny_get(p_room text, p_token text, p_since int default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.ny_rooms; s int;
begin
  select * into r from public.ny_rooms where id=p_room and seen >= now()-interval '7 days';
  if not found then return '{"e":"gone"}'; end if;
  s := public.ny_seat(r,p_token); if s is null then return '{"e":"full"}'; end if;
  return public.ny_view(r,s,coalesce(p_since,0));
end $$;

create or replace function public.ny_do(p_room text, p_token text, p_since int, p_op text, p jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.ny_rooms; i public.ny_items; s int; v int; was int; tk text; txt text; n_ int;
begin
  select * into r from public.ny_rooms where id=p_room and seen >= now()-interval '7 days' for update;
  if not found then return '{"e":"gone"}'; end if;
  s := public.ny_seat(r,p_token); if s is null then return '{"e":"full"}'; end if;

  if p_op='end' then delete from public.ny_rooms where id=r.id; return '{"e":"gone"}'; end if;

  if p_op='tick' then
    if p->>'w'='me' then v := s; else v := 1-s; end if;
    if v=1 and r.t1 is null then return '{"e":"bad"}'; end if;
    -- нөгөө хүний авсан тасалбарыг эзэн нь өөрөө авсан гэж андуурахгүйн тулд эзэн нь авбал шинийг гаргана
    tk := case when v=s and (case v when 0 then r.x0 else r.x1 end) then null else case v when 0 then r.k0 else r.k1 end end;
    if v<>s and tk is not null and not (case v when 0 then r.x0 else r.x1 end) then tk := null; end if;
    tk := coalesce(tk, left(replace(gen_random_uuid()::text,'-',''),20));
    update public.ny_rooms set k0=case v when 0 then tk else k0 end, k1=case v when 1 then tk else k1 end,
      x0=case v when 0 then v<>s else x0 end, x1=case v when 1 then v<>s else x1 end where id=r.id returning * into r;
    return public.ny_view(r,s,coalesce(p_since,0)) || jsonb_build_object('tk',tk);
  end if;

  if p_op in ('msg','ask') then
    txt := p->>'cid'; if coalesce(length(txt),0) not between 8 and 40 then return '{"e":"bad"}'; end if;
    if exists (select 1 from public.ny_items x where x.room=r.id and x.cid=txt) then return public.ny_view(r,s,coalesce(p_since,0)); end if;
    if (select count(*) from public.ny_items x where x.room=r.id and x.at > now()-interval '10 seconds') >= 40 then return '{"e":"slow"}'; end if;
    if p_op='msg' then
      if coalesce(length(p->>'b'),0) not between 1 and 4000 then return '{"e":"bad"}'; end if;
      insert into public.ny_items(room,n,rev,k,by,b,cid) values (r.id,r.nn+1,r.rev+1,'m',s,p->>'b',txt);
    else
      v := (p->>'q')::int;
      if v=0 then      -- өөрийнх нь бичсэн, шифрлэсэн асуулт
        if r.t1 is null or coalesce(length(p->>'b'),0) not between 1 and 1800 then return '{"e":"bad"}'; end if;
      elsif v is null or not public.ny_level(r,v) then return '{"e":"lock"}'; end if;
      -- хариулаагүй асуулт гурваас олон болохгүй, нэг асуулт хоёр удаа гарахгүй
      if (select count(*) from public.ny_items x where x.room=r.id and x.k='q' and (x.a0 is null or x.a1 is null)) >= 3
        or (v>0 and exists (select 1 from public.ny_items x where x.room=r.id and x.k='q' and x.q=v)) then return public.ny_view(r,s,coalesce(p_since,0)); end if;
      insert into public.ny_items(room,n,rev,k,by,q,b,cid) values (r.id,r.nn+1,r.rev+1,'q',s,v,case when v=0 then p->>'b' end,txt);
    end if;
    update public.ny_rooms set nn=nn+1 where id=r.id;
    if r.nn > 1500 then delete from public.ny_items x where x.room=r.id and x.n <= r.nn-1500; end if;

  elsif p_op in ('ans','skip','rx') then
    n_ := (p->>'n')::int;
    select * into i from public.ny_items x where x.room=r.id and x.n=n_ and (x.k='q' or (p_op='rx' and x.k='m'));
    if not found then return '{"e":"bad"}'; end if;
    if p_op='ans' then
      if coalesce(length(p->>'a'),0) not between 1 and 1800 then return '{"e":"bad"}'; end if;
      -- асуулт нь солигдчихсон эсвэл аль хэдийн хариулсан бол юу ч өөрчлөхгүй, шинэ төлөвийг буцаана
      if i.q is distinct from (p->>'q')::int or (case s when 0 then i.a0 else i.a1 end) is not null then return public.ny_view(r,s,coalesce(p_since,0)); end if;
      update public.ny_items x set rev=r.rev+1, a0=case s when 0 then p->>'a' else x.a0 end, a1=case s when 1 then p->>'a' else x.a1 end where x.room=r.id and x.n=n_;
    elsif p_op='skip' then
      v := (p->>'nq')::int; if v is null or r.t1 is null or not public.ny_level(r,v) then return '{"e":"lock"}'; end if;
      if i.q is distinct from (p->>'q')::int or (i.a0 is not null and i.a1 is not null)
        or exists (select 1 from public.ny_items x where x.room=r.id and x.k='q' and x.q=v) then return public.ny_view(r,s,coalesce(p_since,0)); end if;
      update public.ny_items x set rev=r.rev+1, q=v, b=null, a0=null, a1=null where x.room=r.id and x.n=n_;
      if i.q>0 then update public.ny_rooms set sk=array_append(sk,i.q) where id=r.id and not (i.q = any(sk)) and cardinality(sk)<300; end if;
    else
      if (i.k='q' and (i.a0 is null or i.a1 is null)) or (i.k='m' and i."by"=s) or coalesce(p->>'r','') !~ '^[a-h]?$' then return '{"e":"bad"}'; end if;
      txt := nullif(p->>'r','');
      update public.ny_items x set rev=r.rev+1, r0=case s when 0 then txt else x.r0 end, r1=case s when 1 then txt else x.r1 end where x.room=r.id and x.n=n_;
    end if;

  elsif p_op='opt' then
    v := (p->>'l')::int; if v is null or v not in (2,4) then return '{"e":"bad"}'; end if;
    was := r.o0 & r.o1 & v;
    update public.ny_rooms set o0=case when s=0 then case when (p->>'on')::boolean then o0|v else o0 & ~v end else o0 end,
                               o1=case when s=1 then case when (p->>'on')::boolean then o1|v else o1 & ~v end else o1 end where id=r.id returning * into r;
    if was=0 and (r.o0 & r.o1 & v)>0 then
      insert into public.ny_items(room,n,rev,k,by,b) values (r.id,r.nn+1,r.rev+1,'s',s,'l'||v);
      update public.ny_rooms set nn=nn+1 where id=r.id;
    end if;
  else return '{"e":"bad"}'; end if;

  update public.ny_rooms set rev=rev+1, seen=now() where id=r.id returning * into r;
  return public.ny_view(r,s,coalesce(p_since,0));
end $$;

-- Устгал үнэхээр ажиллаж байгааг шалгах: хугацаа нь дууссан ч үлдсэн өрөөний тоо, цагийн ажлын төлөв. Хувийн мэдээлэл буцаахгүй.
create or replace function public.ny_health() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c boolean := false; j text;
begin
  begin
    execute 'select exists (select 1 from cron.job where jobname=''ny-clean'' and active)' into c;
    execute 'select status from cron.job_run_details d join cron.job b using (jobid) where b.jobname=''ny-clean'' order by d.start_time desc limit 1' into j;
  exception when others then null; end;
  return jsonb_build_object('v',3,'hourly',c,'last',j,'late',(select count(*) from public.ny_rooms where seen < now()-interval '7 days 2 hours'));
end $$;
revoke all on function public.ny_health() from public;
grant execute on function public.ny_health() to anon, authenticated;

revoke all on function public.ny_hash(text), public.ny_level(public.ny_rooms,int), public.ny_view(public.ny_rooms,int,int), public.ny_seat(public.ny_rooms,text) from public, anon, authenticated;
revoke all on function public.ny_new(text,text,text,int,text), public.ny_peek(text,text), public.ny_join(text,text,text,text), public.ny_get(text,text,int), public.ny_do(text,text,int,text,jsonb) from public;
grant execute on function public.ny_new(text,text,text,int,text), public.ny_peek(text,text), public.ny_join(text,text,text,text), public.ny_get(text,text,int), public.ny_do(text,text,int,text,jsonb) to anon, authenticated;

-- 7 хоног чимээгүй болсон яриаг цаг тутам устгана
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('ny-clean','17 * * * *','delete from public.ny_rooms where seen < now()-interval ''7 days''');
exception when others then raise notice 'pg_cron: %', sqlerrm; end $$;

notify pgrst, 'reload schema';
select 'V3 бэлэн' as "Нэгнээ нээе", case when exists (select 1 from pg_extension where extname='pg_cron') then 'цаг тутам' else 'шинэ өрөө нээгдэх бүрд' end as "Хуучин яриаг устгах";
