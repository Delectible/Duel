// How much new graphics work each screen of the web build asks for: run it
// after changing how things are drawn, or when a first opening stutters.
//   flutter build web --release --wasm && node tool/web/draws.cjs [DIR] [PORT] [player.json]
// Per screen: frames, links (shader programs built: each can miss frames on
// a phone; after "launch" there should be next to none, or DrawAhead lacks a
// kind), texK (kilopixels of new textures), the most drawn into in one
// frame, and frames over 33 ms (this computer draws in software: slower
// than any phone, so read links first). player.json: the localStorage of a
// player past the first launch ({"flutter.…": "…"}). DPR=2.625 for a real
// phone's sharpness, SHOTS=dir for pictures. Exits 1 past MAX links (12).
const {chromium}=require('playwright'),http=require('http'),fs=require('fs'),path=require('path');
const dir=path.resolve(process.argv[2]||'build/web'),port=+(process.argv[3]||8790),store=process.argv[4];
const T={'.html':'text/html','.js':'text/javascript','.mjs':'text/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png'};
const HOOK=`;(()=>{const G=self.WebGL2RenderingContext;if(!G||G.__h)return;G.__h=1;const c={};const w=(n,f)=>{const o=G.prototype[n];G.prototype[n]=function(...a){(f||(()=>{c[n]=(c[n]||0)+1}))(a);return o.apply(this,a)}};
const src=new WeakMap(),att=new WeakMap();w('shaderSource',a=>src.set(a[0],a[1]));w('attachShader',a=>{att.set(a[0],[...(att.get(a[0])||[]),src.get(a[1])])});w('linkProgram',a=>{c.linkProgram=(c.linkProgram||0)+1;console.log('SH '+JSON.stringify({n,s:att.get(a[0])}))});for(const d of ['drawArrays','drawElements','drawArraysInstanced','drawElementsInstanced'])w(d,()=>{c.draws=(c.draws||0)+1});w('viewport',a=>{c.vp=(c.vp||0)+1;c.vpKpx=(c.vpKpx||0)+a[2]*a[3]/1000});w('texStorage2D',a=>{(c.sizes=c.sizes||[]).push(a[3]+'x'+a[4]);c.tex=(c.tex||0)+1;c.texKpx=(c.texKpx||0)+a[3]*a[4]/1000});w('texImage2D',a=>{if(a.length>6){c.tex=(c.tex||0)+1;c.texKpx=(c.texKpx||0)+a[3]*a[4]/1000}});w('texSubImage2D');w('bindFramebuffer');w('clear');w('renderbufferStorageMultisample',a=>{(c.sizes=c.sizes||[]).push('ms'+a[1]+':'+a[3]+'x'+a[4])});w('blitFramebuffer');w('generateMipmap');
const O=self.OffscreenCanvas&&OffscreenCanvas.prototype;let n=0;const wrap=k=>{const o=O&&O[k];if(o)O[k]=function(...a){const r=o.apply(this,a);console.log('GL '+JSON.stringify({n:n++,t:Math.round(performance.timeOrigin+performance.now()),...c}));for(const x in c)delete c[x];return r}};wrap('transferToImageBitmap');const cib=self.createImageBitmap;self.createImageBitmap=function(s,...a){if(s instanceof OffscreenCanvas){console.log('GL '+JSON.stringify({n:n++,t:Math.round(performance.timeOrigin+performance.now()),...c}));for(const x in c)delete c[x]}return cib.call(self,s,...a)}})();`;
http.createServer((q,r)=>{let p=path.join(dir,decodeURIComponent(q.url.split('?')[0]));if(!fs.existsSync(p)||fs.statSync(p).isDirectory())p=path.join(dir,'index.html');r.writeHead(200,{'content-type':T[path.extname(p)]||'application/octet-stream','cross-origin-opener-policy':'same-origin','cross-origin-embedder-policy':'credentialless'});let b=fs.readFileSync(p);if(/skwasm.*\.js$/.test(p))b=HOOK+b;r.end(b)}).listen(port);
(async()=>{const b=await chromium.launch({args:['--enable-unsafe-swiftshader']});
const c=await b.newContext({viewport:{width:412,height:915},deviceScaleFactor:+(process.env.DPR||0.75)});const p=await c.newPage();const fr=[],gl=[],sh=[];let slow=[];
const on=m=>{const t=m.text();if(t.startsWith('SH '))sh.push(JSON.parse(t.slice(3)));else if(t.startsWith('GL '))gl.push(JSON.parse(t.slice(3)));else if(t.includes('PERF')){for(const x of t.matchAll(/(\d+),(\d+),([^;]+)/g))fr.push([+x[1]/1000,+x[2]/1000,x[3]])}else if(/startup/.test(t)){console.log(t);gl.push({n:-1,t:Date.now(),mark:'CURTAIN LIFTS'})}};
p.on('console',on);
await p.route(u=>!/^localhost$/.test(u.hostname),r=>/gstatic\.com$/.test(new URL(r.request().url()).hostname)&&/canvaskit|skwasm/.test(r.request().url())?(()=>{const f=path.join(dir,'canvaskit',path.basename(new URL(r.request().url()).pathname));return r.fulfill({body:/skwasm.*\.js$/.test(f)?HOOK+fs.readFileSync(f):fs.readFileSync(f),contentType:T[path.extname(f)]})})():r.abort());
if(store)await p.addInitScript(s=>{for(const[k,v]of Object.entries(JSON.parse(s)))localStorage.setItem(k,v)},fs.readFileSync(store,'utf8'));
await p.goto(`http://localhost:${port}/?perf`);let late=0,mark='launch';const seen={};const W=412,done=()=>{const n=gl.length,m=sh.length;const L=sh.slice(done.m||0),G=gl.slice(done.n||0).filter(g=>!g.mark),F=fr.slice(done.f||0);done.n=n;done.m=m;done.f=fr.length;const slow=F.filter(f=>f[1]>33);if(mark!=='launch')late+=L.length;console.log(mark.padEnd(16),'frames',String(G.length).padStart(3),'links',String(L.length).padStart(2),'texK',String(Math.round(G.reduce((a,g)=>a+(g.texKpx||0),0))).padStart(6),'most targets',Math.max(0,...G.map(g=>g.vpKpx||0)).toFixed(0)+'k','draw max',Math.max(0,...F.map(f=>f[1])).toFixed(0),'over33',slow.length)};
const step=async(n,f,ms=1300)=>{mark=n;await f();await p.waitForTimeout(ms);if(process.env.SHOTS)await p.screenshot({path:process.env.SHOTS+'/'+n+'.png'});done()};
await p.waitForTimeout(5500);done();
const click=(x,y)=>()=>p.mouse.click(x,y),esc=()=>p.keyboard.press('Escape'),wheel=async()=>{await p.mouse.move(206,600);for(let i=0;i<25;i++){await p.mouse.wheel(0,+80);await p.waitForTimeout(16)}};
await step('nice',click(206,556));
await step('home-scroll',wheel);
await step('home-up',async()=>{for(let i=0;i<30;i++){await p.mouse.wheel(0,-120);await p.waitForTimeout(16)}});
await step('settings',click(369,40));await step('settings-scroll',wheel);await step('back',esc);
await step('store',click(311,40));await step('back2',esc);
await step('profile',click(75,40));await step('back3',esc);
await step('spades',click(108,740));await step('spades-play',click(206,860),4000);await step('spades-rest',()=>{},2500);await step('back4',esc);await step('back5',esc);
const max=+(process.env.MAX||12);console.log(late>max?'TOO MANY':'ok','links after the launch:',late);process.exit(late>max?1:0)})();
