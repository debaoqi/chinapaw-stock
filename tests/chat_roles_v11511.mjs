import assert from 'node:assert/strict';
import {ctx,vm} from './ui_v190.mjs';
const run=s=>vm.runInContext(s,ctx);
run(`S.me={id:'me',role:'chair'};DB.d.users=[S.me,{id:'buyer',role:'buyer',name:'采购主管'},{id:'gm',role:'gm',name:'孙博'},{id:'ops',role:'ops',name:'运营经理'},{id:'custom',role:'buyer',name:'Kwame',pos:'director'},{id:'mixed',role:'acct',name:{zh:'张三',en:'Accountant'}},{id:'noen',role:'keeper',name:'Kofi',pos:'zh-only'}];DB.d.settings=[{id:'app',positions:[{id:'director',role:'buyer',n:{zh:'采购总监',en:'Purchasing Director',fr:'Directeur des achats'}},{id:'zh-only',role:'keeper',n:{zh:'仓库主管',en:''}}]}];DB.d.chat=[{id:'dm-gm',type:'dm',mem:['me','gm']}];DB.d.msg=[];DB.ver++;S.lang='en';`);
const before=run('JSON.stringify(DB.d.users)');
assert.equal(run("userName('buyer')"),'Purchasing Manager');
assert.equal(run("userName('gm')"),'孙博');
assert.equal(run("chName(DB.get('chat','dm-gm'))"),'孙博（General Manager）');
let row=run("chatListRow(DB.get('chat','dm-gm'))");assert.ok(row.includes('chat-person-title'));assert.ok(row.includes('General Manager'));assert.ok(!row.includes('badge'));
assert.equal(run("userName('mixed')"),'张三','Do not lose a real name when English field contains a generic role');
assert.equal(run("userTitle(DB.get('users','custom'))"),'Purchasing Director');
assert.equal(run("userTitle(DB.get('users','noen'))"),'Warehouse Manager','Missing custom English falls back to a recognizable base role');
for(const [lang,buyer,gm] of [['zh','采购经理','总经理'],['fr','Responsable des achats','Directeur général'],['pt','Gerente de compras','Diretor-geral'],['ar','مدير المشتريات','المدير العام'],['sw','Meneja wa Ununuzi','Meneja Mkuu']]){
 run(`S.lang='${lang}'`);assert.equal(run("userName('buyer')"),buyer);assert.equal(run("userTitle(DB.get('users','gm'))"),gm);assert.equal(run("userDisplayName(DB.get('users','gm'))"),'孙博');assert.ok(run("chName(DB.get('chat','dm-gm'))").includes(gm));
}
run("S.lang='fr'");assert.equal(run("userTitle(DB.get('users','custom'))"),'Directeur des achats');
for(const lang of run('Object.keys(LN)').filter(l=>!['zh','en','fr','pt','ar','sw'].includes(l))){
 run(`S.lang='${lang}';trDict('${lang}')['Purchasing Manager']='${lang} localized buyer';`);assert.equal(run("userName('buyer')"),lang+' localized buyer','Other languages use the translation cache');
}
run("S.lang='en'");const search=run("chatSearchIdentity(DB.get('users','buyer'))");for(const q of ['采购主管','Purchasing Manager','Responsable des achats','Meneja wa Ununuzi'])assert.ok(search.includes(q),q+' remains searchable');
run("S.lang='fr'");assert.ok(run("messagePreview({by:'buyer',text:'中文',tr:{en:'English fallback'}})").endsWith('English fallback'));run("S.lang='en'");
assert.equal(run('JSON.stringify(DB.d.users)'),before,'Language changes must not rename accounts or alter permissions');
assert.ok(run("messagePreview({by:'buyer',text:'原文',tr:{en:'Translated preview'}})").endsWith('Translated preview'));
assert.ok(run("messagePreview({by:'buyer',text:'原文',voice:'voice.mp4',tr:{en:'Old transcript'}})").endsWith('[Voice]'));
console.log('Chat roles PASS: real names with translated titles; aliases, custom labels, '+run('Object.keys(LN).length')+' language paths, multilingual search and cached previews; account data unchanged.');
