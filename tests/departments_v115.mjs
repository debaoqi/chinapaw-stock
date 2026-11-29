import {readFileSync} from 'node:fs';
import {pg,push,cur,seed,assert} from './integrity_fixture.mjs';
try{
for(const [id,role] of [['chair','chair'],['field','field'],['sales2','sales'],['ops2','ops'],['gm2','gm']]){await pg.query('insert into jxc_users(id,role,code,name,pw_hash,active) values($1,$2,$1,$1,\'h\',true)',[id,role]);await pg.query('insert into jxc_sessions values($1,$1,now())',[id])}
await seed('partners',{id:'BACKUP_FORMAT_PROOF',type:'sup',n:{zh:'Backup format fixture'}});
for(const name of ['v1.14.10_leave_dates.sql','v1.15.0_departments.sql']){const sql=readFileSync(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');await pg.exec(sql);await pg.exec(sql)}
assert.equal((await pg.query("select exists(select 1 from jxc_policy_backups b,jsonb_array_elements(b.snapshot->'docs') x where b.version='1.15.0' and x->>'k'='partners' and x->>'id'='BACKUP_FORMAT_PROOF' and x->'d'->>'type'='sup') ok")).rows[0].ok,true,'Backup includes document kind, ID and complete document payload');
await seed('products',{id:'p',n:{zh:'Product'},code:'P',cost:10,price:20});
await seed('partners',{id:'c',type:'cus',n:{zh:'Customer'},creditLimit:100000,paymentDays:30});await seed('wh',{id:'W1',n:{zh:'Store'}});
const deny=async(tok,k,d)=>assert.notEqual(await push(tok,k,d),true,`${tok} must not write ${k}`);
await deny('field','partners',{id:'c',type:'cus',del:true});
await pg.exec("update jxc_users set is_admin=true where id='field'");
await deny('field','settings',{id:'app',base:'USD'});
await assert.rejects(pg.query('select jxc_admin_user($1,$2::jsonb,null)',['field',JSON.stringify({id:'buyer',role:'gm'})]),/backend|后台/i);
await pg.exec("update jxc_users set is_admin=false where id='field'");
await deny('field','ships',{id:'FORGED_SHIPMENT',by:'field',status:'delivered'});
await deny('buyer','products',{...await cur('products','p'),cost:1});
await deny('owner','products',{...await cur('products','p'),price:30});
const req={id:'CP',by:'field',type:'customer',target:'newc',changes:{type:'cus',n:{zh:'Approved customer'},phone:'123',city:{zh:'Accra'}},stage:'acct',status:'pending'};
assert.equal(await push('field','approval_request',req),true);
const review=async(tok,id,ok=true,note='Approved',pw=null)=>pg.query('select jxc_policy_review($1,$2,$3,$4,$5)',[tok,id,ok,note,pw]);
await assert.rejects(review('field','CP'));await assert.rejects(review('sales','CP'));
await review('acct','CP');assert.equal(await cur('partners','newc'),undefined);await assert.rejects(review('acct','CP'));await review('ops','CP');assert.equal((await cur('partners','newc')).n.zh,'Approved customer');await assert.rejects(review('ops','CP'));
const pr={id:'PRICE',by:'buyer',type:'price',target:'p',changes:{cost:12},before:{cost:10},status:'pending'};assert.equal(await push('buyer','approval_request',pr),true);await assert.rejects(review('ops','PRICE'));await review('owner','PRICE');assert.equal((await cur('products','p')).cost,12);
assert.equal(await push('buyer','approval_request',{...pr,id:'STALE'}),true);await assert.rejects(review('owner','STALE'),/Price changed/);
await deny('field','approval_request',{...pr,id:'BADPRICE',by:'field'});
const so={id:'S',by:'field',cus:'c',wh:'W1',pay:'credit',items:[{pid:'p',qty:1,price:20}],status:'sales_review'};
await deny('field','so',{...so,status:'submitted'});assert.equal(await push('field','so',so),true);let s=await cur('so','S');await deny('acct','so',{...s,status:'credit_gm',fin:{by:'acct'}});await deny('field','so',{...s,status:'submitted',salesApproval:{by:'field'}});
assert.equal(await push('sales','so',{...s,status:'submitted',salesApproval:{by:'sales',t:Date.now()}}),true);s=await cur('so','S');assert.equal(await push('acct','so',{...s,status:'credit_gm',fin:{by:'acct'}}),true);s=await cur('so','S');await deny('ops','so',{...s,status:'approved',gmok:{by:'ops'}});
// Sufficient stock before final credit approval, preserving reservation checks.
await seed('stockreq',{id:'OPEN115',status:'approved',wh:'W1',items:[{pid:'p',qty:10,uc:10}]});
await seed('moves',{id:'stock',pid:'p',wh:'W1',qty:10,uc:10,type:'init',ref:'OPEN115'});
assert.equal(await push('owner','so',{...s,status:'approved',gmok:{by:'owner'}}),true);
await pg.query('select jxc_dispatch_remind($1,$2)',['field','S']);await pg.query('select jxc_dispatch_remind($1,$2)',['field','S']);assert.equal(Number((await pg.query("select count(*) n from jxc_push_events where event_key like 'dispatch-remind:S:%'")).rows[0].n),1);await assert.rejects(pg.query('select jxc_dispatch_remind($1,$2)',['buyer','S']));
const leave={id:'L3',by:'field',startDate:'2026-12-01',endDate:'2026-12-03',days:3,status:'submitted'};
assert.equal(await push('field','leave',leave),true);let l=await cur('leave','L3');await deny('ops','leave',{...l,status:'approved',approval:{by:'ops'}});assert.equal(await push('sales','leave',{...l,salesApproval:{by:'sales',t:1}}),true);l=await cur('leave','L3');await deny('gm2','leave',{...l,status:'approved',approval:{by:'gm2'}});assert.equal(await push('ops','leave',{...l,status:'approved',approval:{by:'ops'}}),true);
assert.equal(await push('field','leave',{...leave,id:'L4',endDate:'2026-12-04',days:4}),true);l=await cur('leave','L4');assert.equal(await push('sales','leave',{...l,salesApproval:{by:'sales'}}),true);l=await cur('leave','L4');await deny('ops','leave',{...l,status:'approved',approval:{by:'ops'}});assert.equal(await push('gm2','leave',{...l,status:'approved',approval:{by:'gm2'}}),true);
const staff={id:'STAFF',type:'staff',by:'ops2',target:'field',changes:{action:'disable',role:'field'},stage:'sales',status:'pending'};
// Expense boundaries and separation of registration, review, booking and payment.
for(const [id,amount,next] of [['E3000',3000,'approved'],['E3001',3000.01,'gm_pending']]){
 assert.equal(await push('sales','exp',{id,by:'sales',amt:amount,special:true,status:'submitted',note:'Special travel'}),true);
 let e=await cur('exp',id);await deny('sales','exp',{...e,status:next,op:{by:'sales'}});
 assert.equal(await push('ops','exp',{...e,status:next,op:{by:'ops'}}),true);e=await cur('exp',id);
 if(next==='gm_pending'){await deny('acct','exp',{...e,status:'booked',bk:{by:'acct'}});assert.equal(await push('gm2','exp',{...e,status:'approved',gm:{by:'gm2'}}),true);e=await cur('exp',id)}
 assert.equal(await push('acct','exp',{...e,status:'booked',bk:{by:'acct'}}),true);e=await cur('exp',id);await deny('acct','exp',{...e,status:'paid',pd:{by:'acct',ref:'receipt'}});assert.equal(await push('cashier','exp',{...e,status:'paid',pd:{by:'cashier',ref:'receipt'}}),true);
}
await deny('field','exp',{id:'UNAPPROVED_ADVANCE',by:'field',amt:10,special:true,status:'sales_review'});
assert.equal(await push('field','approval_request',{id:'ADV',type:'advance',by:'field',target:'',changes:{amount:50,note:'Customer visit'},stage:'sales',status:'pending'}),true);
await review('sales','ADV');await review('ops','ADV');assert.equal(await push('field','exp',{id:'EADV',by:'field',amt:50,special:true,advance:'ADV',status:'sales_review',note:'Customer visit'}),true);
let ea=await cur('exp','EADV');await deny('ops','exp',{...ea,status:'approved',op:{by:'ops'}});assert.equal(await push('sales','exp',{...ea,status:'submitted',salesApproval:{by:'sales'}}),true);
await seed('sr',{id:'RET',by:'sales',status:'pending',so:'S',wh:'W1',items:[{pid:'p',qty:1}]});let ret=await cur('sr','RET');await deny('keeper','sr',{...ret,status:'done',xby:'keeper'});assert.equal(await push('acct','sr',{...ret,finApproval:{by:'acct'}}),true);
await deny('field','approval_request',{...req,id:'FORGED',target:'forged',changes:{...req.changes,creditLimit:999999}});
const visible=async(role,k,d)=>(await pg.query('select jxc_doc_visible(u,$2,$3::jsonb) ok from jxc_users u where u.id=$1',[role,k,JSON.stringify(d)])).rows[0].ok;
assert.equal(await visible('sales','so',{by:'field'}),true);assert.equal(await visible('sales','so',{by:'buyer'}),false);assert.equal(await visible('field','fin',{by:'field'}),false);
assert.equal(await push('ops2','approval_request',staff),true);await assert.rejects(review('ops2','STAFF'));await review('sales2','STAFF');assert.equal((await pg.query("select active from jxc_users where id='field'")).rows[0].active,true);await review('ops','STAFF');assert.equal((await pg.query("select active from jxc_users where id='field'")).rows[0].active,false);assert.equal((await pg.query("select count(*) n from jxc_sessions where user_id='field'")).rows[0].n,0);
console.log('Departments SQL PASS: idempotent migration; role/forged-write denials; customer dual approval; GM-only price/stale protection; sales initial review; 3/4 day leave; personnel two-stage disable and session revocation.');
}finally{await pg.close()}


