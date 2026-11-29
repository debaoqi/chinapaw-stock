import assert from 'node:assert/strict';
import {ctx,vm} from './ui_v190.mjs';
const run=s=>vm.runInContext(s,ctx);
run(`DB.d.users=[{id:'f',name:'Salesperson',role:'field'},{id:'s',name:'Manager',role:'sales'},{id:'b',name:'Buyer',role:'buyer'},{id:'o',role:'ops'},{id:'g',role:'gm'}];DB.d.so=[{id:'FS',by:'f',status:'sales_review',items:[]},{id:'BS',by:'b',status:'draft',items:[]}];DB.d.leave=[];`);
for(const [role,allow,deny] of [
 ['field',['so','customer_request','report','att_view'],['mgmt','po','product_manage','customer_manage','fin','take','business_control']],
 ['sales',['sales_review','customer_manage','staff_review','att_view','report'],['fin','po','product_manage']],
 ['buyer',['po','product_manage','supplier_manage','price_request','stock'],['take','so_ship','so_fin','fin','customer_manage']],
 ['keeper',['po_recv','so_ship','take','stock'],['product_manage','po','fin','customer_manage']],
 ['acct',['so_fin','grn_fin','tk_fin','exp_book'],['so_ship','po_recv','product_manage']],
 ['ops',['so_fin','grn_fin','tk_fin','tk_final','staff_final','att_view','exp_approve'],['so_ship','po_recv']],
 ['gm',['mgmt','po_recv','so_fin','staff_final','product_manage'],[]]
]){run(`S.me={id:'x',role:'${role}'}`);for(const p of allow)assert.equal(run(`can('${p}')`),true,role+':'+p);for(const p of deny)assert.equal(run(`can('${p}')`),false,role+':'+p);for(const v of ['work','policy_requests','report','att_stats','docs'])assert.equal(typeof run(`V.${v}()`),'string');}
run(`S.me={id:'f',role:'field'}`);let html=run('V.work()');for(const action of ["go('po_new')","go('m_products')","go('fin')","go('mgmt')","go('business_control')"])assert.ok(!html.includes(action));
run('S.me.admin=true');assert.equal(run("can('mgmt')"),false);assert.equal(run("can('logi_edit')"),false);
run(`S.me={id:'s',role:'sales'}`);assert.equal(run("policySalesInitial(DB.get('so','FS'))"),true);assert.equal(run("policyAttendanceVisible('f')"),true);assert.equal(run("policyAttendanceVisible('b')"),false);
run(`S.me={id:'o',role:'ops'}`);assert.equal(run("leaveReviewer({by:'f',days:3,status:'submitted'})"),'sales');assert.equal(run("leaveReviewer({by:'f',days:3,salesApproval:{by:'s'},status:'submitted'})"),'ops');assert.equal(run("leaveReviewer({by:'f',days:4,salesApproval:{by:'s'},status:'submitted'})"),'gm');assert.equal(run('expNeedsGm({amt:3000,special:true})'),false);assert.equal(run('expNeedsGm({amt:3000.01,special:true})'),true);assert.equal(run('expNeedsGm({amt:9000,special:false})'),false);
assert.equal(run('expLimit({amount:5000,approvalLimit:750})'),750,'Existing payment thresholds are preserved');
assert.equal(run("expAct({by:'o',status:'submitted'})"),'');assert.equal(run("expAct({by:'f',status:'sales_review'})"),'');
run(`DB.cloud=true;S.me={id:'s',role:'sales'};purgeRestrictedCache()`);assert.equal(run("DB.all('so').map(x=>x.id).join(',')"),'FS');
run(`S.me={id:'f',role:'field'};purgeRestrictedCache()`);assert.equal(run("DB.all('so').length"),1);assert.equal(run("policyCanReview({type:'price',by:'b',status:'pending'})"),false);
console.log('Department UI PASS: seven role matrices, hidden work entries, scoped manager data, leave routing, special expense boundary and cache revocation.');
