-- Department approval policy. No historical balances, postings or approved documents are rewritten.
begin;
create table if not exists jxc_policy_backups(version text primary key,created_at timestamptz not null default now(),snapshot jsonb not null);
alter table jxc_policy_backups enable row level security;
revoke all on jxc_policy_backups from public,anon,authenticated;
insert into jxc_policy_backups(version,snapshot) select '1.15.0',jsonb_build_object('docs',(select coalesce(jsonb_agg(jsonb_build_object('k',d.k,'id',d.id,'d',d.d,'u',d.u,'by_user',d.by_user,'seq',d.seq,'updated_at',d.updated_at)),'[]') from jxc_docs d),'users',(select coalesce(jsonb_agg(to_jsonb(u)),'[]') from jxc_users u)) on conflict do nothing;
do $$begin
 if to_regprocedure('jxc_flow_ok_v115_base(jxc_users,text,jsonb,boolean,jsonb)') is null then
  alter function jxc_flow_ok(jxc_users,text,jsonb,boolean,jsonb) rename to jxc_flow_ok_v115_base;
  alter function jxc_can_write(text,text,jsonb) rename to jxc_can_write_v115_base;
  alter function jxc_doc_visible(jxc_users,text,jsonb) rename to jxc_doc_visible_v115_base;
 end if;
end $$;
create or replace function jxc_can_write(r text,k text,d jsonb) returns boolean language sql immutable as $$
select case
 when k='approval_request' then true
 when k='products' then r in ('chair','gm','ops','buyer')
 when k='ships' then r in ('chair','gm','ops','keeper')
 when k in ('stockreq','transfer','adjust','writeoff','qc') and r in ('buyer','sales','field') then false
 when k='sr' and r='field' then false
 when k in ('pr','sr') and r in ('acct','ops') then true
 when k='partners' then case when d->>'type'='sup' then r in ('chair','gm','ops','buyer') else r in ('chair','gm','ops','sales','acct') end
 when r='gm' then jxc_can_write_v115_base('chair',k,d)
 when r='ops' and k in ('so','grn','counts') then true
 else jxc_can_write_v115_base(r,k,d) end $$;
create or replace function jxc_doc_visible(me jxc_users,k text,pdoc jsonb) returns boolean language plpgsql stable as $$
declare author_role text;
begin
 if k='approval_request' then return pdoc->>'by'=me.id or me.role in ('chair','gm','ops') or me.role='acct' and pdoc->>'type' in ('customer','price','advance') or me.role='sales' and (pdoc->>'type'='staff' or pdoc->>'type' in ('advance','attendance') and exists(select 1 from jxc_users u where u.id=pdoc->>'by' and u.role='field'));end if;
 if k='exp' and me.role='sales' then return pdoc->>'by'=me.id or exists(select 1 from jxc_users u where u.id=pdoc->>'by' and u.role='field');end if;
 if k='so' and me.role='sales' then return exists(select 1 from jxc_users u where u.id=pdoc->>'by' and u.role in ('sales','field'));end if;
 if k in ('sr','receipt') and me.role='sales' then return exists(select 1 from jxc_docs s join jxc_users u on u.id=s.d->>'by' where s.k='so' and s.id=pdoc->>'so' and u.role in ('sales','field'));end if;
 if me.role='field' and k in ('po','grn','pr','fin','invoice','refund','allocation','counts','account','reconcile','period','opening_balance','stockreq','transfer','qc','writeoff','lcadj') then return false;end if;
 if me.role in ('field','sales') and k='ships' then return exists(select 1 from jxc_docs s where s.k='so' and s.id=pdoc->>'ref' and (s.d->>'by'=me.id or me.role='sales' and exists(select 1 from jxc_users u where u.id=s.d->>'by' and u.role in ('sales','field'))));end if;
 return jxc_doc_visible_v115_base(me,k,pdoc);
end $$;
create or replace function jxc_flow_ok(p_me jxc_users,p_k text,p_d jsonb,p_has boolean,p_od jsonb) returns boolean language plpgsql stable as $$
declare r text:=p_me.role;ns text:=p_d->>'status';os text:=p_od->>'status';ar text;a jsonb:=p_d;b jsonb:=p_od;reviewer text;days numeric;amount numeric;needs_gm boolean;
begin
 if p_k in ('settings','wh') and r not in ('chair','gm') then return false;end if;
 if p_k='ships' and r not in ('chair','gm','ops','keeper') then return false;end if;
 if p_k='approval_request' then
  if p_has or p_d->>'by' is distinct from p_me.id or ns is distinct from 'pending' or p_d ? 'reviews' or coalesce((p_d->>'del')::boolean,false) then return false;end if;
  if p_d->>'type'='customer' then return r in ('chair','gm','ops','sales','field') and p_d->>'stage'='acct' and p_d->'changes'->>'type'='cus' and not exists(select 1 from jxc_docs where k='partners' and id=p_d->>'target') and nullif(trim(coalesce(p_d->'changes'->'n'->>'zh',p_d->'changes'->'n'->>'en')),'') is not null
   and not exists(select 1 from jsonb_object_keys(p_d->'changes') x where x not in ('type','n','phone','city'));end if;
  if p_d->>'type'='price' then
   if r not in ('chair','gm','ops','buyer') or not exists(select 1 from jxc_docs where k='products' and id=p_d->>'target' and not coalesce((d->>'del')::boolean,false)) or jsonb_typeof(p_d->'changes')<>'object' or p_d->'changes'='{}'::jsonb or exists(select 1 from jsonb_object_keys(p_d->'changes') x where x not in ('cost','price','minPrice','prices')) then return false;end if;
   if exists(select 1 from jsonb_each(p_d->'changes') e where e.key<>'prices' and (jsonb_typeof(e.value)<>'number' or e.value::text::numeric<0)) then return false;end if;
   if p_d->'changes' ? 'prices' and (jsonb_typeof(p_d->'changes'->'prices')<>'object' or exists(select 1 from jsonb_each(p_d->'changes'->'prices') e where jsonb_typeof(e.value)<>'number' or e.value::text::numeric<0)) then return false;end if;
   return true;
  end if;
  if p_d->>'type'='staff' then return r in ('chair','gm','ops','sales') and p_d->>'stage'=case when r='sales' then 'staff_final' else 'sales' end and p_d->'changes'->>'action' in ('hire','enable','disable','role') and p_d->'changes'->>'role' in ('sales','field') and (case when p_d->'changes'->>'action'='hire' then length(trim(p_d->'changes'->>'name'))>0 else exists(select 1 from jxc_users where id=p_d->>'target' and role in ('sales','field')) end);end if;
  if p_d->>'type'='advance' then return r in ('chair','gm','ops','sales','field') and (p_d->'changes'->>'amount')::numeric>0 and (p_d->'changes'->>'amount')::numeric::text not in ('NaN','Infinity','-Infinity') and length(trim(p_d->'changes'->>'note'))>=2 and p_d->>'stage'=case when r='field' then 'sales' else 'ops' end;end if;
  if p_d->>'type'='attendance' then return r<>'chair' and p_d->>'target'=p_me.id and (p_d->'changes'->>'date')::date is not null and length(trim(p_d->'changes'->>'note'))>=2 and p_d->>'stage'=case when r='field' then 'sales' else 'ops' end;end if;
  return false;
 end if;
 if p_k='partners' then
  -- Customer creation happens only after both financial and operations approval.
  if not p_has and p_d->>'type'='cus' then return false;end if;
  if p_has and p_d->>'type' is distinct from p_od->>'type' then return false;end if;
  if p_d->>'type'='cus' and r not in ('chair','gm','ops','sales','acct') then return false;end if;
  if p_d->>'type'='sup' and r not in ('chair','gm','ops','buyer') then return false;end if;
  if r='acct' and (not p_has or (a-array['creditLimit','paymentDays','u','_q']) is distinct from (b-array['creditLimit','paymentDays','u','_q'])) then return false;end if;
  if (a->'creditLimit' is distinct from b->'creditLimit' or a->'paymentDays' is distinct from b->'paymentDays') and r not in ('chair','gm','ops','acct') then return false;end if;
  return true;
 end if;
 if p_k='products' then
  if r not in ('chair','gm','ops','buyer') then return false;end if;
  if p_has and (a->'cost' is distinct from b->'cost' or a->'price' is distinct from b->'price' or a->'prices' is distinct from b->'prices' or a->'minPrice' is distinct from b->'minPrice') then return false;end if;
  return true;
 end if;
 if p_k='leave' then
  if not p_has then
   days:=(p_d->>'days')::numeric;
   return r<>'chair' and p_d->>'by'=p_me.id and ns='submitted' and days>=1 and days=trunc(days) and days=((p_d->>'endDate')::date-(p_d->>'startDate')::date+1) and not(p_d ? 'session' or p_d ? 'salesApproval' or p_d ? 'approval');
  end if;
  select role into ar from jxc_users where id=b->>'by';
  reviewer:=case when ar='gm' then 'chair' when ar='ops' then 'gm' when ar='field' and not(b ? 'salesApproval') then 'sales' when (b->>'days')::numeric>3 then 'gm' else 'ops' end;
  if os is distinct from 'submitted' or b->>'by'=p_me.id or (r<>reviewer and r<>'chair') then return false;end if;
  if (a-array['status','approval','salesApproval','reject','u','_q']) is distinct from (b-array['status','approval','salesApproval','reject','u','_q']) then return false;end if;
  if reviewer='sales' and ns='submitted' then return a->'salesApproval'->>'by'=p_me.id and not (b ? 'salesApproval') and a->'approval' is not distinct from b->'approval' and a->'reject' is not distinct from b->'reject';end if;
  return ns in ('approved','rejected') and (reviewer<>'sales' or ns='rejected') and a->'salesApproval' is not distinct from b->'salesApproval' and a->'approval'->>'by'=p_me.id and (ns<>'rejected' or length(trim(a->>'reject'))>=2);
 end if;
 if p_k='exp' then
  if not p_has then
   if r='field' and coalesce((a->>'special')::boolean,false) and not exists(select 1 from jxc_docs where k='approval_request' and id=a->>'advance' and d->>'type'='advance' and d->>'status'='approved' and d->>'by'=p_me.id and (d->'changes'->>'amount')::numeric>=(a->>'amt')::numeric) then return false;end if;
   return a->>'by'=p_me.id and (a->>'amt')::numeric>0 and (a->>'amt')::numeric::text not in ('NaN','Infinity','-Infinity') and ns=case when r='field' and coalesce((a->>'special')::boolean,false) then 'sales_review' else 'submitted' end and not(a ? 'op' or a ? 'gm' or a ? 'salesApproval' or a ? 'bk' or a ? 'pd');
  end if;
  if (a-array['status','op','gm','salesApproval','bk','bt','pd','rj','seen','accountId','u','_q']) is distinct from (b-array['status','op','gm','salesApproval','bk','bt','pd','rj','seen','accountId','u','_q']) then return false;end if;
  if b->>'by'=p_me.id then return (os in ('submitted','sales_review') and ns='void' and (a-array['status','u','_q'])=(b-array['status','u','_q'])) or (os='rejected' and ns=os and (a-array['seen','u','_q'])=(b-array['seen','u','_q']));end if;
  needs_gm:=coalesce((b->>'special')::boolean,false) and (b->>'amt')::numeric>3000;
  if ns='rejected' then return length(trim(a->'rj'->>'note'))>=2 and a->'rj'->>'by'=p_me.id and ((os='sales_review' and r in ('chair','gm','sales')) or (os='submitted' and r in ('chair','gm','ops')) or (os='gm_pending' and r in ('chair','gm')) or (os='approved' and r in ('chair','gm','ops','acct')));end if;
  if os='sales_review' then return r in ('chair','gm','sales') and ns='submitted' and a->'salesApproval'->>'by'=p_me.id and (a-array['status','salesApproval','u','_q'])=(b-array['status','salesApproval','u','_q']);end if;
  if os='submitted' then return r in ('chair','gm','ops') and ns=case when needs_gm then 'gm_pending' else 'approved' end and a->'op'->>'by'=p_me.id and (a-array['status','op','u','_q'])=(b-array['status','op','u','_q']);end if;
  if os='gm_pending' then return r in ('chair','gm') and b->'op'->>'by'<>p_me.id and ns='approved' and a->'gm'->>'by'=p_me.id and (a-array['status','gm','u','_q'])=(b-array['status','gm','u','_q']);end if;
  if os='approved' then return r in ('chair','gm','ops','acct') and b ? 'op' and (not needs_gm or b ? 'gm') and ns='booked' and a->'bk'->>'by'=p_me.id and (a-array['status','bk','bt','u','_q'])=(b-array['status','bk','bt','u','_q']);end if;
  if os='booked' then return r in ('chair','gm','cashier') and b->'bk'->>'by'<>p_me.id and ns='paid' and a->'pd'->>'by'=p_me.id and length(trim(a->'pd'->>'ref'))>=2 and (a-array['status','pd','accountId','u','_q'])=(b-array['status','pd','accountId','u','_q']);end if;
  return false;
 end if;
 if p_k in ('pr','sr') then
  if not p_has and a ? 'finApproval' then return false;end if;
  if p_has and os='pending' and ns='pending' and a->'finApproval' is distinct from b->'finApproval' then
   return r in ('chair','gm','ops','acct') and b->>'by'<>p_me.id and not(b ? 'finApproval') and a->'finApproval'->>'by'=p_me.id and (a-array['finApproval','u','_q'])=(b-array['finApproval','u','_q']);
  end if;
  if p_has and (a->'finApproval' is distinct from b->'finApproval' or ns='done' and not(b ? 'finApproval')) then return false;end if;
 end if;
 if p_k='moves' and a->>'type' in ('po_ret','so_ret') and not exists(select 1 from jxc_docs where k=case when a->>'type'='po_ret' then 'pr' else 'sr' end and id=a->>'ref' and d ? 'finApproval') then return false;end if;
 if p_k='grn' and p_has and os='submitted' and (a->'fin'->>'by' is distinct from p_me.id or b->>'by'=p_me.id) then return false;end if;
 if p_k='so' then
  select role into ar from jxc_users where id=coalesce(b->>'by',a->>'by');
  if p_has and (os='sales_review' or os='submitted' and ar='field' and not(b ? 'salesApproval')) and r in ('chair','gm','sales') and b->>'by'<>p_me.id and ns in ('submitted','rejected') and a->'salesApproval'->>'by'=p_me.id then
   return (a-array['status','salesApproval','rj','rjBy','u','_q'])=(b-array['status','salesApproval','rj','rjBy','u','_q']) and (ns<>'rejected' or length(trim(a->>'rj'))>=2);
  end if;
  if ns in ('draft','sales_review','submitted') and (not p_has or os in ('draft','rejected')) then
   if a ? 'salesApproval' or a ? 'fin' or a ? 'gmok' or (r='field' and ns='submitted') then return false;end if;
   if ns='sales_review' then a:=jsonb_set(a,'{status}','"submitted"');end if;
  elsif p_has and ns<>'draft' then
   if a->'salesApproval' is distinct from b->'salesApproval' then return false;end if;
   if os in ('sales_review','submitted') and ar='field' and not(b ? 'salesApproval') then return false;end if;
   if os='submitted' and ns in ('approved','credit_gm','rejected') then
    if r not in ('chair','gm','ops','acct') or b->>'by'=p_me.id then return false;end if;
    if ns<>'rejected' and a->'fin'->>'by' is distinct from p_me.id then return false;end if;
    p_me.role:='acct';
   end if;
   if os='credit_gm' and ns='approved' and (r not in ('chair','gm') or b->>'by'=p_me.id or b->'fin'->>'by'=p_me.id or a->'gmok'->>'by' is distinct from p_me.id) then return false;end if;
  end if;
  if p_has and ns='draft' then
   if b->>'by'<>p_me.id or os not in ('sales_review','submitted','credit_gm') then return false;end if;
   return (a-array['status','salesApproval','fin','gmok','u','_q'])=(b-array['status','salesApproval','fin','gmok','u','_q']) and not(a ? 'salesApproval' or a ? 'fin' or a ? 'gmok');
  end if;
 end if;
 if p_k='po' and ns='ordered' and (not p_has or os='draft') and exists(select 1 from jsonb_array_elements(a->'items') i join jxc_docs p on p.k='products' and p.id=i->>'pid' where (i->>'price')::numeric<>coalesce((p.d->>'cost')::numeric,0)) then return false;end if;
 if r='ops' and p_k='grn' then p_me.role:='acct';end if;
 if r='ops' and p_k='counts' and os='pending' then p_me.role:='acct';end if;
 if r='gm' and p_me.role='gm' then p_me.role:='chair';end if;
 return jxc_flow_ok_v115_base(p_me,p_k,a,p_has,b);
exception when invalid_text_representation or datetime_field_overflow or numeric_value_out_of_range then return false;
end $$;

-- Review is an atomic server operation. Clients cannot forge approvals with jxc_push.
create or replace function jxc_policy_review(p_token text,p_id text,p_ok boolean,p_note text default '',p_password text default null) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare me jxc_users;q jsonb;c jsonb;oldtarget jsonb;stage text;nextstage text;target text;nowms bigint:=floor(extract(epoch from clock_timestamp())*1000);k text;newdoc jsonb;n integer;code text;staff jxc_users;
begin
 me:=jxc_me_row(p_token);perform pg_advisory_xact_lock(hashtext('jxc_push_business'));
 select d into q from jxc_docs where jxc_docs.k='approval_request' and id=p_id for update;
 if q is null or q->>'status'<>'pending' or q->>'by'=me.id or p_ok is null then raise exception 'Request unavailable or self-approval prohibited';end if;
 stage:=case q->>'type' when 'customer' then coalesce(q->>'stage','acct') when 'price' then 'gm' else coalesce(q->>'stage','sales') end;
 if not(me.role in ('chair','gm') or me.role=stage or stage='staff_final' and me.role='ops') then raise exception 'Department approval permission required';end if;
 if exists(select 1 from jsonb_array_elements(coalesce(q->'reviews','[]')) x where x->>'by'=me.id) then raise exception 'Independent reviewer required';end if;
 if not p_ok and length(trim(coalesce(p_note,'')))<2 then raise exception 'Rejection reason required';end if;
 c:=q->'changes';target:=q->>'target';
 if p_ok then
  nextstage:=case when q->>'type'='customer' and stage='acct' then 'ops' when q->>'type'='staff' and stage='sales' then 'staff_final' when q->>'type' in ('advance','attendance') and stage='sales' then 'ops' else null end;
  if nextstage is null then
   if q->>'type'='customer' then
    if exists(select 1 from jxc_docs where jxc_docs.k='partners' and id=target) then raise exception 'Customer already exists';end if;
    newdoc:=(c-array['id','by','status','del','u'])||jsonb_build_object('id',target,'by',q->>'by','t',nowms,'u',nowms,'approvedRequest',p_id);
    insert into jxc_docs(k,id,d,u,by_user) values('partners',target,newdoc,nowms,me.id);
   elsif q->>'type'='price' then
    select d into oldtarget from jxc_docs where jxc_docs.k='products' and id=target for update;
    if oldtarget is null or coalesce((oldtarget->>'del')::boolean,false) then raise exception 'Product unavailable';end if;
    if exists(select 1 from jsonb_object_keys(c) x where coalesce(oldtarget->x,'null'::jsonb) is distinct from coalesce(q->'before'->x,'null'::jsonb)) then raise exception 'Price changed since request; submit again';end if;
    newdoc:=oldtarget||c||jsonb_build_object('priceApproval',jsonb_build_object('request',p_id,'by',me.id,'t',nowms),'u',nowms);
    update jxc_docs set d=newdoc,u=nowms,by_user=me.id,seq=nextval('jxc_seq'),updated_at=now() where jxc_docs.k='products' and id=target;
   elsif q->>'type'='staff' then
    if c->>'role' not in ('sales','field') then raise exception 'Sales department only';end if;
    if c->>'action'='hire' then
     if length(coalesce(p_password,''))<6 then raise exception 'Initial password minimum six characters';end if;
     code:=case when c->>'role'='sales' then '333333' else '777777' end;n:=0;
     while exists(select 1 from jxc_users where jxc_users.code=code||case when n=0 then '' else '-'||n::text end) loop n:=n+1;end loop;
     code:=code||case when n=0 then '' else '-'||n::text end;
     insert into jxc_users(code,name,role,wh,active,pw_hash,is_admin) values(code,c->>'name',c->>'role','W1',true,crypt(p_password,gen_salt('bf')),false) returning id into target;
    else
     select * into staff from jxc_users where id=target for update;
     if staff.id is null or staff.role not in ('sales','field') or target=me.id then raise exception 'Invalid sales staff target';end if;
     if c->>'action'='role' and coalesce(staff.is_admin,false) then raise exception 'Administrator roles require chairman review';end if;
     update jxc_users set active=case c->>'action' when 'enable' then true when 'disable' then false else active end,role=case when c->>'action'='role' then c->>'role' else role end,pos=case when c->>'action'='role' then null else pos end where id=target;
     if c->>'action' in ('disable','role') then delete from jxc_sessions where user_id=target;end if;
    end if;
   end if;
  end if;
 end if;
 q:=q||jsonb_build_object('status',case when not p_ok then 'rejected' when nextstage is not null then 'pending' else 'approved' end,'stage',coalesce(nextstage,stage),'appliedTarget',target,'reviews',coalesce(q->'reviews','[]')||jsonb_build_array(jsonb_build_object('by',me.id,'t',nowms,'note',left(coalesce(p_note,''),2000))),'u',nowms);
 update jxc_docs set d=q,u=nowms,by_user=me.id,seq=nextval('jxc_seq'),updated_at=now() where jxc_docs.k='approval_request' and id=p_id;
 insert into jxc_audit(user_id,action,k,doc_id,detail) values(me.id,'department_review','approval_request',p_id,jsonb_build_object('ok',p_ok,'stage',stage,'next',nextstage));
 return jsonb_build_object('ok',true,'status',q->>'status','stage',q->>'stage');
end $$;
revoke all on function jxc_policy_review(text,text,boolean,text,text) from public;
grant execute on function jxc_policy_review(text,text,boolean,text,text) to anon,authenticated,service_role;

create or replace function jxc_dispatch_remind(p_token text,p_so text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare me jxc_users;s jsonb;targets text[];eventkey text;
begin
 me:=jxc_me_row(p_token);select d into s from jxc_docs where k='so' and id=p_so;
 if s is null or s->>'status'<>'approved' or not(s->>'by'=me.id or me.role in ('chair','gm','ops') or me.role='sales' and exists(select 1 from jxc_users where id=s->>'by' and role in ('sales','field'))) then raise exception 'Released sales order access required';end if;
 select array_agg(id) into targets from jxc_users where active and role in ('keeper','ops') and id<>me.id;
 if coalesce(array_length(targets,1),0)=0 then raise exception 'No active warehouse or operations recipient';end if;
 eventkey:='dispatch-remind:'||p_so||':'||floor(extract(epoch from now())/120)::bigint;
 insert into jxc_push_events(event_key,recipients,body) values(eventkey,targets,'有已审批销售单待发货，请在华宝进销存查看并处理') on conflict do nothing;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function jxc_dispatch_remind(text,text) from public;
grant execute on function jxc_dispatch_remind(text,text) to anon,authenticated,service_role;

create or replace function jxc_policy_notify() returns trigger language plpgsql security definer set search_path=public,extensions as $$
declare roles text[]:=array[]::text[];targets text[];ar text;st text:=new.d->>'status';
begin
 if new.k not in ('so','leave','approval_request') then return new;end if;
 if tg_op='UPDATE' and st is not distinct from old.d->>'status' and new.d->'stage' is not distinct from old.d->'stage' and new.d->'salesApproval' is not distinct from old.d->'salesApproval' then return new;end if;
 if new.k='so' then roles:=case st when 'sales_review' then array['sales','ops'] when 'submitted' then array['acct','ops'] when 'credit_gm' then array['gm','acct','ops'] when 'approved' then array['keeper','ops'] else array['ops'] end;
 elsif new.k='leave' and st='submitted' then
  select role into ar from jxc_users where id=new.d->>'by';roles:=array[case when ar='gm' then 'chair' when ar='ops' then 'gm' when ar='field' and not(new.d ? 'salesApproval') then 'sales' when (new.d->>'days')::numeric>3 then 'gm' else 'ops' end];
 elsif new.k='approval_request' then
  if st='pending' then roles:=case new.d->>'stage' when 'sales' then array['sales'] when 'staff_final' then array['ops','gm'] when 'ops' then array['ops'] when 'acct' then array['acct'] else array['gm'] end;
  elsif new.d->>'type'='price' and st='approved' then roles:=array['acct','ops'];end if;
 end if;
 select array_agg(id) into targets from jxc_users where active and id<>new.by_user and (role=any(roles) or id=new.d->>'by');
 if coalesce(array_length(targets,1),0)>0 then insert into jxc_push_events(event_key,recipients,body) values('policy:'||new.k||':'||new.id||':'||new.seq,targets,'您有新的部门审批或业务状态提醒，请打开华宝进销存查看') on conflict do nothing;end if;
 return new;
end $$;
drop trigger if exists jxc_policy_notify_trigger on jxc_docs;
create trigger jxc_policy_notify_trigger after insert or update on jxc_docs for each row execute function jxc_policy_notify();
-- The earlier operational trigger also serves transfers and receipts; align its leave threshold.
do $$declare def text;f record;begin
 select pg_get_functiondef('jxc_queue_operational_push()'::regprocedure) into def;
 def:=replace(def,'<=2','<=3');execute def;
 select pg_get_functiondef('jxc_count_begin(text,text)'::regprocedure) into def;
 def:=replace(def,'not in (''chair'',''keeper'')','not in (''chair'',''gm'',''keeper'')');execute def;
 select pg_get_functiondef('jxc_master_guard()'::regprocedure) into def;
 def:=replace(def,'not in (''chair'',''gm'',''acct'')','not in (''chair'',''gm'',''ops'',''acct'')');execute def;
 -- Historical administrator flags cannot bypass the new department policy.
 for f in select oid from pg_proc where pronamespace='public'::regnamespace and proname in ('jxc_admin_user','jxc_reset') loop
  select pg_get_functiondef(f.oid) into def;
  def:=replace(def,' and not coalesce(a.is_admin,false)','');execute def;
 end loop;
end $$;
commit;
select 'departments_115_ready' status;


