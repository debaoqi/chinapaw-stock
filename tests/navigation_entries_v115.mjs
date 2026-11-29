import assert from 'node:assert/strict';
import {ctx,vm} from './ui_v190.mjs';
const run=s=>vm.runInContext(s,ctx);
for(const role of ['chair','gm','ops','buyer','clerk','keeper','acct','field','sales','cashier']){
 run(`S.me={id:'navigation-check',role:'${role}'};S.lang='zh';`);
 const home=run('V.home()'),work=run('V.work()');
 assert.equal((work.match(/onclick="go\('vehicles'\)"/g)||[]).length,run('vehicleAllowed()')?1:0,role+' vehicle entry must follow existing permissions');
 assert.equal(work.includes("go('import_data')"),['chair','acct'].includes(role),role+' retains approved Excel entry');
 assert.equal(work.includes("go('logi_svc')"),run("can('logi')"),role+' retains freight shortcut');
 for(const route of ['money_accounts','ledger','opening_balances'])assert.ok(!work.includes("go('"+route+"')"),role+' does not enable deferred finance module '+route);
 assert.ok(!home.includes('销售开单'),role+' has no duplicate home sales entry');
 if(run("can('so')"))assert.ok(work.includes('销售开单'),role+' keeps sales entry in workbench');
}
run(`S.me={id:'navigation-check',role:'gm'};vehicleDraft={id:'draft',by:'navigation-check'};`);
const scan=run('V.vehicle_scan()');
for(const action of ['vehicleCapture()','vehicleUpload()','vehicleSave()'])assert.ok(scan.includes(action),'Scan flow keeps '+action);
assert.ok(run('V.vehicles()').includes('vehicleOpen()'),'Archive exposes new scan');
console.log('Navigation regression PASS: vehicle entry survives final policy override for all 10 roles; Excel/freight restored with existing permissions; deferred finance hidden; one sales entry; capture/upload/archive actions retained.');
