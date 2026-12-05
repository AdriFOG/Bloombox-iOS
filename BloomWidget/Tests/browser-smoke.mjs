import { chromium, webkit } from 'playwright';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
const html=await readFile(new URL('../Resources/index.html',import.meta.url));
const server=createServer((req,res)=>{if(req.url!=='/'){res.writeHead(404);res.end();return}res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});res.end(html)});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
const url='http://127.0.0.1:'+server.address().port+'/';
let checks=0;
async function waitFor(page,predicate,arg){for(let i=0;i<100;i++){if(await page.evaluate(predicate,arg))return;await new Promise(r=>setTimeout(r,100))}throw Error('Timed out: '+predicate.toString())}
function ok(value,label){assert.ok(value,label);checks++}
try {
for(const [name,engine] of [['Chromium',chromium],['WebKit',webkit]]){
const browser=await engine.launch({headless:true});
try{
const context=await browser.newContext({viewport:{width:1100,height:850}});
await context.addInitScript(()=>{
 const bridge=window.webkit||{};
 bridge.messageHandlers={...(bridge.messageHandlers||{}),bloomExport:{postMessage:value=>{window.__lastExport=value}}};
 window.webkit=bridge;
});
const page=await context.newPage(),errors=[];
page.on('pageerror',e=>errors.push(String(e)));page.on('dialog',d=>d.accept());
const design=async()=>{await page.evaluate(()=>{window.__lastExport=null;document.querySelector('#export').click()});await waitFor(page,()=>window.__lastExport!==null);return page.evaluate(()=>JSON.parse(window.__lastExport.content))};
await page.goto(url);
await page.locator('#canvas .layer').first().waitFor();
ok(await page.locator('#canvas .layer').count()===6,name+' startup');
await page.locator('#new').click();
ok(await page.locator('#canvas .layer').count()===0,name+' new');
await page.locator('#tools button').first().click();
let before=(await design()).layers[0];
const box=await page.locator('#canvas .layer').first().boundingBox();
ok(!!box,name+' layer visible');
await page.mouse.move(box.x+box.width/2,box.y+box.height/2);
await page.mouse.down();await page.mouse.move(box.x+box.width/2+24,box.y+box.height/2+12,{steps:5});await page.mouse.up();
let after=(await design()).layers[0];
ok(after.x>before.x&&after.y>before.y,name+' pointer drag');
await page.locator('#undo').click();ok((await design()).layers[0].x===before.x,name+' undo');
await page.locator('#redo').click();ok((await design()).layers[0].x===after.x,name+' redo');
await page.locator('#elementSearch').fill('medidor');ok(await page.locator('#tools button:visible').count()===1,name+' search');
await page.locator('#elementSearch').fill('');
await page.locator('#new').click();
await page.locator('#tools button').evaluateAll(nodes=>nodes.forEach(n=>n.click()));
ok(await page.locator('#canvas .layer').count()===25,name+' all layers');
ok((await design()).layers.length===25,name+' export');
await page.locator('#preview').click();ok(await page.locator('#canvas .resizeHandle').count()===0,name+' preview');
await page.locator('#layers button').first().click();ok(await page.locator('#preview').textContent()==='Vista previa',name+' exits preview');
await page.locator('#saveDesign').click();await page.locator('#library').click();ok(await page.locator('#libraryItems .libraryItem').count()===1,name+' saved design');await page.locator('#closeLibrary').click();
await page.locator('#name').fill('Regression '+name);await waitFor(page,n=>JSON.parse(localStorage.getItem('bloomwidget.v1')||'{}').name===n,'Regression '+name);
await page.reload();ok(await page.locator('#name').inputValue()==='Regression '+name,name+' draft restoration');
const fixture={format:'bloomwidget',version:1,name:'Importación',size:'small',layers:[{type:'text',text:'Visible',x:4,y:4,w:90,h:30},{type:'gauge',source:'battery',condition:'batteryBelow',threshold:20,x:20,y:35,w:60,h:60}]};
await page.locator('#file').setInputFiles({name:'test.bloomwidget',mimeType:'application/json',buffer:Buffer.from(JSON.stringify(fixture))});
await waitFor(page,()=>document.querySelector('#name').value==='Importación');ok((await design()).layers.length===2,name+' import');
await page.locator('#preview').click();ok(await page.locator('#canvas .layer').count()===1,name+' default condition');
await page.locator('#scenario').selectOption('low');ok(await page.locator('#canvas .layer').count()===2,name+' low battery condition');
await page.locator('#file').setInputFiles({name:'bad.bloomwidget',mimeType:'application/json',buffer:Buffer.from(JSON.stringify({...fixture,version:999}))});
await waitFor(page,()=>document.querySelector('#status').textContent.startsWith('Error:'));ok((await design()).name==='Importación',name+' invalid import preserves document');
await page.setViewportSize({width:390,height:844});await waitFor(page,()=>document.querySelector('#canvas').getBoundingClientRect().width>0);
ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),name+' mobile no horizontal overflow');
ok(errors.length===0,name+' no page errors: '+errors.join('; '));
await context.close();
}finally{await browser.close()}
}
console.log('Browser checks passed:',checks);
}finally{server.close()}
