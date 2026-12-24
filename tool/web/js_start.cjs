// The start in Flutter's older engine (Safari and Firefox get it), here in
// Chromium with WebAssembly turned off and Safari's way of drawing: run it
// after touching the launch, home's pictures or DrawAhead.
//   flutter build web --release --wasm && node tool/web/js_start.cjs [DIR] [PORT] [player.json] [profile.cpuprofile]
// BAD: pixels copied back from the graphics chip (toImageSync: a full stop
// each, see plainWebEngine), or shaders built after the launch's start.
const {chromium}=require('playwright'),http=require('http'),fs=require('fs'),path=require('path');
const [,,dir0='build/web',port0='8792',store,prof]=process.argv,eng='js',thr=1;const dir=path.resolve(dir0),port=+port0;
const T={'.html':'text/html','.js':'text/javascript','.mjs':'text/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png'};
http.createServer((q,r)=>{let p=path.join(dir,decodeURIComponent(q.url.split('?')[0]));if(!fs.existsSync(p)||fs.statSync(p).isDirectory())p=path.join(dir,'index.html');let b=fs.readFileSync(p);
if(eng==='js'&&p.endsWith('flutter_bootstrap.js'))b=Buffer.from(b.toString().replace('blink:!0','blink:!1').replace('engineInitializer.initializeEngine()','engineInitializer.initializeEngine({canvasKitForceMultiSurfaceRasterizer:true})'));
r.writeHead(200,{'content-type':T[path.extname(p)]||'application/octet-stream','cross-origin-opener-policy':'same-origin','cross-origin-embedder-policy':'credentialless'});r.end(b)}).listen(port);
(async()=>{const b=await chromium.launch({args:['--enable-unsafe-swiftshader']});
const c=await b.newContext({viewport:{width:412,height:915},deviceScaleFactor:0.75});const p=await c.newPage();
const fr=[];p.on('console',m=>{const t=m.text();if(/startup|Duel:/.test(t))console.log(t);if(t.includes('PERF'))for(const x of t.matchAll(/(\d+),(\d+),([^;]*)/g))fr.push([+x[1]/1000,+x[2]/1000,x[3]])});
await p.route(u=>u.hostname!=='localhost',r=>/canvaskit|skwasm/.test(r.request().url())?(()=>{const u=new URL(r.request().url()).pathname;const k=u.indexOf('/chromium/')>0?'chromium/':'';const f=path.join(dir,'canvaskit',k+path.basename(u));return r.fulfill({body:fs.readFileSync(f),contentType:T[path.extname(f)]})})():r.abort());
if(store)await p.addInitScript(s=>{for(const[k,v]of Object.entries(JSON.parse(s)))localStorage.setItem(k,v)},fs.readFileSync(store,'utf8'));
await p.addInitScript(()=>{new PerformanceObserver(l=>{for(const e of l.getEntries())(window.__lt=window.__lt||[]).push([Math.round(e.startTime),Math.round(e.duration)])}).observe({entryTypes:['longtask']})});
await p.addInitScript(()=>{const G=WebGL2RenderingContext.prototype;window.__ln=[];window.__rp=[];const o=G.linkProgram;G.linkProgram=function(a){window.__ln.push(Math.round(performance.now()));return o.call(this,a)};const r=G.readPixels;G.readPixels=function(...a){window.__rp.push(Math.round(performance.now()));return r.apply(this,a)}});
const cdp=await c.newCDPSession(p);await cdp.send('Emulation.setCPUThrottlingRate',{rate:+thr});
if(prof){await cdp.send('Profiler.enable');await cdp.send('Profiler.setSamplingInterval',{interval:500});await cdp.send('Profiler.start')}
await p.goto(`http://localhost:${port}/?perf`);await p.waitForTimeout(7500);const f0=fr.length;
{await p.keyboard.press('Escape');await p.waitForTimeout(500);const h=await p.evaluate(()=>[window.__ln,window.__rp.length]);console.log('programs built at',JSON.stringify(h[0]),'pixel copies',h[1]);const f1=fr.length;await p.mouse.move(206,600);for(let k=0;k<4;k++)for(let i=0;i<30;i++){await p.mouse.wheel(0,k%2?-40:40);await p.waitForTimeout(16)}
await p.waitForTimeout(600);const F=fr.slice(f1),q=(i,x)=>{const v=F.map(f=>f[i]).sort((a,b)=>a-b);return v.length?v[Math.floor(x*(v.length-1))].toFixed(1):'-'};console.log('scroll frames',F.length,'build p50/p95',q(0,.5),q(0,.95),'draw p50/p95/max',q(1,.5),q(1,.95),q(1,1),'late programs',await p.evaluate(n=>window.__ln.length-n,h[0].length))}
if(process.env.SHOT)await p.screenshot({path:process.env.SHOT});
if(prof){const {profile}=await cdp.send('Profiler.stop');fs.writeFileSync(prof,JSON.stringify(profile))}
console.log('long tasks (start,ms):',JSON.stringify((await p.evaluate(()=>window.__lt||[])).filter(x=>x[1]>=80)));
console.log('frames',fr.length,'worst build+draw',JSON.stringify(fr.map((f,i)=>[i,...f.slice(0,2).map(Math.round),f[2]]).sort((a,b)=>b[1]+b[2]-a[1]-a[2]).slice(0,10)));
const lt=(await p.evaluate(()=>window.__lt||[])),ln=await p.evaluate(()=>window.__ln),rp=await p.evaluate(()=>window.__rp.length),first=ln[0]||0,late=ln.filter(t=>t>first+2000).length;
const ok=rp===0&&late<=12;console.log(ok?'ok':'BAD','pixel copies',rp,'(0), programs built after the first 2 s',late,'(12 at most)');process.exit(ok?0:1)})();
