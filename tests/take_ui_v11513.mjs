import assert from 'node:assert/strict';
import {ctx,vm} from './ui_v190.mjs';
const run=s=>vm.runInContext(s,ctx),elements=new Map(),calls=[],notices=[];
ctx.document.querySelector=key=>{if(!elements.has(key))elements.set(key,{textContent:'',className:'',value:'',innerHTML:'',style:{}});return elements.get(key)};
ctx.mockCountRPC=async(name,args)=>{calls.push({name,args});return {id:'count-a',no:'TK-test',wh:'W1',by:'keeper',status:'counting',integritySnapshot:true,items:[{pid:'p',sys:'5',real:''}]}};
ctx.mockToast=t=>notices.push(t);
run("S.me={id:'keeper',role:'keeper'};S.lang='zh';S.token='session';S.form={kind:'take',wh:'W1',items:[],note:''};toast=mockToast;");
for(const lang of ['zh','en']){run(`S.lang='${lang}'`);const html=run('V.take()');assert.match(html,/class="take-actions"/);assert.ok(html.includes(lang==='zh'?'开始盘点':'Start count'));assert.ok(!html.includes('Start count &amp; freeze warehouse'));assert.ok(!html.slice(html.indexOf('class="take-actions"'),html.indexOf('class="take-summary"')).includes('开始盘点并冻结仓库'));assert.equal((html.match(/id="tkN"/g)||[]).length,1);const footer=html.slice(html.indexOf('class="bbar take-submit"'));assert.ok(!footer.includes('tkN'));assert.ok(!footer.includes('class="total"'));assert.ok(html.indexOf('take-summary')<html.indexOf('点击')||lang==='en');assert.match(html,/<button class="bigbtn ghost" disabled onclick="openScan/);}
run('S.lang="zh";DB.cloud=true;rpc=mockCountRPC;render=()=>{}');await run('beginCount()');assert.equal(calls[0].name,'jxc_count_begin');assert.equal(calls[0].args.p_wh,'W1');assert.equal(run('S.form.countId'),'count-a');assert.equal(run('S.form.integritySnapshot'),true,'Short button still obtains the frozen server snapshot');assert.ok(!run('V.take()').includes('ghost" disabled onclick="openScan'));
run('tkSet(0,"5")');assert.equal(elements.get('#tkN').textContent,0,'Numeric string book quantities do not create false differences');assert.equal(elements.get('#tkItems').textContent,1);
run('tkSet(0,"3")');assert.equal(elements.get('#tkN').textContent,1);assert.equal(elements.get('#tkd0').textContent,'-2');
run('tkSet(0,"")');assert.equal(elements.get('#tkN').textContent,0,'Blank entries are not differences');
run('tkAdd("p")');assert.equal(elements.get('#tkN').textContent,1);assert.equal(elements.get('#tkr0').value,1);assert.equal(elements.get('#tkd0').textContent,'-4','Scanner refreshes row and summary together');
console.log('Count UI PASS: short bilingual actions, totals above the list, submit-only footer, start still freezes via RPC, manual/scan summary and row values remain consistent.');
