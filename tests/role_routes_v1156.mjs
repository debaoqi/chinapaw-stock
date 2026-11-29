import assert from 'node:assert/strict';
import {ctx,vm} from './ui_v190.mjs';
const run=s=>vm.runInContext(s,ctx);
ctx.matchMedia=()=>({matches:false});
let pages=0,links=0;
for(const role of ['chair','gm','ops','buyer','clerk','keeper','acct','field','sales','cashier']){
 run(`S.me={id:'audit-${role}',role:'${role}'};S.lang='zh';S.params={};S.view='home'`);
 for(const view of ['home','work','me','business_control','stock','docs','fin','logi','m_partners','vehicles','report','att_stats','policy_requests']){
 const need=run(`NEED['${view}']||null`);if(need&&!run(`can('${need}')`))continue;
 const html=run(`V.${view}()`);pages++;
 for(const match of html.matchAll(/onclick="([^"]*)"/g))for(const target of match[1].matchAll(/(?:go|tab)\('([^']+)'/g)){
 const route=target[1],rule=run(`NEED['${route}']||null`);links++;
 assert.equal(run(`typeof V['${route}']`),'function',role+':'+view+' missing '+route);
 assert.ok(!rule||run(`can('${rule}')`),role+':'+view+' links to forbidden '+route);
 }
 }
 if(run("can('so_ship')")){
 const card=[...run('V.work()').matchAll(/<button[^>]+onclick="([^"]+)"[^>]*>([\s\S]*?)<\/button>/g)].find(x=>x[2].includes('销售出库'));
 assert.ok(card,'Warehouse action exists');
 run("S.docSeg='po';S.docF='ordered';var routeTestTab=tab;tab=v=>{S.view=v}");
 try{run(card[1]);assert.equal(run('S.view'),'docs');assert.equal(run('S.docSeg'),'so');assert.equal(run('S.docF'),'approved');}finally{run('tab=routeTestTab')}
 }
 assert.equal(run('V.vehicles()').includes('vehicleOpen()'),run("vehicleAllowed()&&S.me.role!=='acct'"),role+' scan control respects read-only status');
}
run(`S.me={id:'mine',role:'field'};DB.d.so=[{id:'own-order',by:'mine',status:'approved'},{id:'other-order',by:'other',status:'approved'}];DB.d.moves=[{ref:'own-order',type:'so_out',qty:-2,t:Date.now()},{ref:'other-order',type:'so_out',qty:-99,t:Date.now()}];`);
const home=run('V.home()');
assert.match(home,/<div class="n" data-notr>2<\/div><div class="l">我的今日销量/,'Personal dispatched quantities exclude other staff');
assert.ok(!home.includes("tab('fin')"),'Personal homepage has no forbidden finance links');
console.log(`Role route PASS: ${pages} rendered role/pages, ${links} links; dispatch resets stale filters, scan respects read-only access, personal sales excludes coworkers.`);

