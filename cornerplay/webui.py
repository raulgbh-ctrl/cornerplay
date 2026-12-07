"""The web library: your games in any browser on the home network (another PC, a tablet, a
phone), served by the phone remote's server (remote.py) under /web, behind the same code.

Made for a phone first (it can go on the home screen: /web/manifest.json): Home has what is
playing, what you played last and the downloads; Library searches, filters and sorts every
game; a game opens a sheet with its playtime and what can be done. Queue an install, an
update or "install tonight" from the sofa or the office. Starting a game from the
web is left out on purpose: whoever sits at the PC decides that.

The App keeps a snapshot of the library for it (refreshed on the UI thread whenever the
library changes), so the server thread never touches Qt objects.
"""
import json

ACTIONS = ("install", "update", "tonight", "cancel")


def routes(snapshot, act):
    """snapshot() -> {"games": [...], "downloads": [...]}; act(action, key) -> "" or an error."""

    def page(method, query, body):
        return 200, "text/html; charset=utf-8", PAGE.encode()

    def games(method, query, body):
        return 200, "application/json", json.dumps(snapshot()).encode()

    def action(method, query, body):
        if method != "POST":
            return 405, "application/json", b'{"ok":false}'
        what, key = body.get("action"), body.get("key")
        if what not in ACTIONS or not isinstance(key, str):
            return 400, "application/json", b'{"ok":false}'
        err = act(what, key)
        return 200, "application/json", json.dumps({"ok": not err, "error": err}).encode()

    def manifest(method, query, body):
        return 200, "application/manifest+json", json.dumps(MANIFEST).encode()

    def icon(method, query, body):
        return 200, "image/svg+xml", ICON.encode()

    return {"/web": page, "/web/api/games": games, "/web/api/act": action,
            "/web/manifest.json": manifest, "/web/icon.svg": icon}


ICON = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><rect width="512" height="512" rx="112" fill="#16141a"/>
<path d="M150 150h150a62 62 0 0 1 62 62v150H212a62 62 0 0 1-62-62z" fill="#f0a868"/><circle cx="330" cy="182" r="34" fill="#16141a"/></svg>"""

MANIFEST = {"name": "Cornerplay", "short_name": "Cornerplay", "start_url": "/web", "scope": "/",
            "display": "standalone", "background_color": "#16141a", "theme_color": "#16141a",
            "icons": [{"src": "/web/icon.svg", "sizes": "any", "type": "image/svg+xml", "purpose": "any"}]}

PAGE = """<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#16141a"><meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-title" content="Cornerplay">
<link rel="manifest" href="/web/manifest.json" crossorigin="use-credentials"><link rel="icon" href="/web/icon.svg">
<link rel="apple-touch-icon" href="/web/icon.svg">
<title>Cornerplay</title><style>
:root{--bg:#16141a;--fg:#f2eee8;--muted:#a59f99;--card:#24212a;--card2:#2e2a35;--line:#3a3640;--accent:#f0a868;--on:#1b1b1f;--ok:#7bd88f;--top:env(safe-area-inset-top);--bot:env(safe-area-inset-bottom)}
@media (prefers-color-scheme: light){:root{--bg:#f6f2ec;--fg:#1d1b20;--muted:#625d58;--card:#fff;--card2:#efe9e2;--line:#ddd5cc}}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;font:15px/1.35 system-ui,-apple-system,sans-serif;background:var(--bg);color:var(--fg);padding-bottom:calc(72px + var(--bot))}
header{position:sticky;top:0;z-index:3;background:var(--bg);padding:calc(12px + var(--top)) 16px 10px}
h1{font-size:24px;margin:4px 0 10px}h2{font-size:17px;margin:22px 16px 10px}
.bar{display:flex;gap:8px;align-items:center}input{flex:1;min-width:0;font:inherit;padding:11px 14px;border-radius:12px;border:1px solid var(--line);background:var(--card);color:var(--fg)}
.chips{display:flex;gap:8px;overflow-x:auto;padding:10px 0 2px;scrollbar-width:none}.chips::-webkit-scrollbar{display:none}
.chip{flex:none;padding:7px 13px;border-radius:999px;border:1px solid var(--line);background:transparent;color:var(--fg);font:inherit;font-size:13px}
.chip.on{background:var(--accent);border-color:var(--accent);color:var(--on);font-weight:700}
nav{position:fixed;left:0;right:0;bottom:0;z-index:4;display:flex;background:var(--card);border-top:1px solid var(--line);padding:6px 6px calc(6px + var(--bot))}
nav button{flex:1;background:none;border:0;color:var(--muted);font:inherit;font-size:12px;padding:6px 0;display:flex;flex-direction:column;align-items:center;gap:3px}
nav button.on{color:var(--accent);font-weight:700}nav svg{width:22px;height:22px}
nav .n{position:relative;display:flex}nav .n i{position:absolute;top:-4px;right:-10px;background:var(--accent);color:var(--on);font-style:normal;font-size:10px;font-weight:700;border-radius:8px;padding:0 5px}
.now{margin:0 16px;padding:14px 16px;border-radius:16px;background:linear-gradient(120deg,var(--accent),#e0785a);color:var(--on)}
.now b{display:block;font-size:17px}
.row{display:flex;gap:12px;overflow-x:auto;padding:0 16px 4px;scroll-snap-type:x mandatory;scroll-padding:0 16px;scrollbar-width:none}.row::-webkit-scrollbar{display:none}
.row .c{flex:none;width:128px;scroll-snap-align:start}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(102px,1fr));gap:12px;padding:6px 16px 16px}
@media (min-width:700px){.grid{grid-template-columns:repeat(auto-fill,minmax(150px,1fr))}}
.c{background:var(--card);border-radius:12px;overflow:hidden;border:0;padding:0;color:inherit;font:inherit;text-align:left;cursor:pointer}
.c img{width:100%;aspect-ratio:2/3;object-fit:cover;background:var(--card2);display:block}.c.off img{opacity:.55;filter:saturate(.6)}
.c .t{padding:7px 9px 1px;font-weight:600;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.c .s{padding:0 9px 8px;color:var(--muted);font-size:11.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.c .s.ok{color:var(--ok)}
.c .p{height:3px;background:var(--line)}.c .p i{display:block;height:100%;background:var(--accent)}
.card{margin:0 16px 10px;background:var(--card);border-radius:14px;padding:12px 14px}
.dl{display:flex;gap:12px;align-items:center}.dl img{width:44px;height:58px;border-radius:8px;object-fit:cover;background:var(--card2)}
.dl .m{flex:1;min-width:0}.dl b{display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.dl small{color:var(--muted)}
progress{width:100%;height:6px;appearance:none;border:0;border-radius:3px;background:var(--line);overflow:hidden;margin-top:6px}
progress::-webkit-progress-bar{background:var(--line)}progress::-webkit-progress-value{background:var(--accent)}progress::-moz-progress-bar{background:var(--accent)}
.disk{height:8px;border-radius:4px;background:var(--line);overflow:hidden;margin:8px 0 4px}.disk i{display:block;height:100%;background:var(--accent)}
.muted{color:var(--muted);font-size:13px}.empty{padding:30px 16px;text-align:center;color:var(--muted)}
.btn{padding:12px;border-radius:12px;border:0;background:var(--accent);color:var(--on);font:inherit;font-weight:700;width:100%;margin-top:8px;cursor:pointer}
.btn.ghost{background:transparent;border:1px solid var(--line);color:var(--fg);font-weight:600}.btn.small{width:auto;padding:8px 12px;margin:0}
#sheet{position:fixed;inset:0;z-index:5;display:none;background:rgba(0,0,0,.5)}
#sheet .in{position:absolute;left:0;right:0;bottom:0;max-height:88vh;overflow:auto;background:var(--bg);border-radius:20px 20px 0 0;padding:10px 18px calc(18px + var(--bot))}
#sheet .grab{width:40px;height:5px;border-radius:3px;background:var(--line);margin:0 auto 14px}
#sheet .hd{display:flex;gap:14px}#sheet .hd img{width:96px;aspect-ratio:2/3;border-radius:10px;object-fit:cover;background:var(--card2)}
#sheet h3{margin:2px 0 6px;font-size:19px}
.facts{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:14px 0 4px}.facts div{background:var(--card);border-radius:10px;padding:9px 11px}.facts small{display:block;color:var(--muted);font-size:11.5px}
#msg{position:fixed;left:50%;bottom:calc(84px + var(--bot));transform:translateX(-50%);z-index:6;background:var(--fg);color:var(--bg);padding:10px 16px;border-radius:12px;display:none;font-size:14px;max-width:90vw}
.off-line{margin:0 16px 10px;padding:9px 12px;border-radius:10px;background:var(--card2);color:var(--muted);font-size:13px;display:none}
</style></head><body>
<header><h1 id="ttl">Cornerplay</h1>
<div id="lbar" style="display:none"><div class="bar"><input id="q" type="search" placeholder="Search your games" autocomplete="off"></div>
<div class="chips" id="fchips"></div><div class="chips" id="schips"></div></div></header>
<div class="off-line" id="offl">Can't reach your PC right now. Showing what it last said.</div>
<section id="home"></section><section id="lib" style="display:none"><div class="grid" id="grid"></div></section>
<section id="dls" style="display:none"></section>
<nav><button data-t="home" class="on"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/></svg>Home</button>
<button data-t="lib"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="7" height="9" rx="1.5"/><rect x="14" y="3" width="7" height="9" rx="1.5"/><rect x="3" y="15" width="7" height="6" rx="1.5"/><rect x="14" y="15" width="7" height="6" rx="1.5"/></svg>Library</button>
<button data-t="dls"><span class="n"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M12 3v12m0 0l-5-5m5 5l5-5M4 19h16"/></svg><i id="dln" style="display:none"></i></span>Downloads</button>
<button data-t="remote"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="6" y="2" width="12" height="20" rx="3"/><circle cx="12" cy="9" r="3"/><path d="M10 16h4"/></svg>Remote</button></nav>
<div id="sheet"><div class="in"><div class="grab"></div><div id="sbody"></div></div></div><div id="msg"></div>
<script>
let data={games:[],downloads:[],playing:[],disk:{}},tab='home',filt='',sort='az',open=null;
const $=id=>document.getElementById(id);
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const hrs=s=>!s?'Not played':s<3600?Math.max(1,Math.round(s/60))+' min':(s/3600).toFixed(s<36000?1:0)+' h';
const ago=t=>{if(!t)return 'Never';const d=Math.floor((Date.now()/1000-t)/86400);return d<1?'Today':d<2?'Yesterday':d<30?d+' days ago':new Date(t*1000).toLocaleDateString()};
const gb=b=>(b/1e9).toFixed(b<1e10?1:0)+' GB';
function say(t){const m=$('msg');m.textContent=t;m.style.display='block';clearTimeout(say.t);say.t=setTimeout(()=>m.style.display='none',2600)}
async function act(action,key){try{const r=await (await fetch('/web/api/act',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action,key})})).json();
say(r.ok?({install:'Install queued',update:'Update queued',tonight:'Installs tonight',cancel:'Cancelled'}[action]):(r.error||'Could not do that'))}catch(e){say('Could not reach your PC')}load()}
function status(g){return g.job?(g.job+' '+Math.max(0,Math.floor(g.progress))+'%'):g.installed?(g.update?'Update ready':'Installed'):'Not installed'}
function card(g,eager){return '<button class="c'+(g.installed?'':' off')+'" data-k="'+esc(g.key)+'"><img'+(eager?'':' loading="lazy"')+' src="'+esc(g.cover)+'" alt="">'+
(g.job?'<div class="p"><i style="width:'+Math.max(2,g.progress)+'%"></i></div>':'')+'<div class="t">'+esc(g.title)+'</div><div class="s'+(g.installed&&!g.job?' ok':'')+'">'+esc(status(g))+'</div></button>'}
function wire(root){root.querySelectorAll('.c[data-k]').forEach(x=>x.onclick=()=>sheet(x.dataset.k))}
function dlRow(d){const g=data.games.find(x=>x.title===d.title)||{};return '<div class="card dl"><img src="'+esc(g.cover||'')+'" alt=""><div class="m"><b>'+esc(d.title)+'</b><small>'+esc(d.detail||'')+'</small><progress max="100" value="'+Math.max(0,d.progress||0)+'"></progress></div>'+
(g.key?'<button class="btn ghost small" data-c="'+esc(g.key)+'">Cancel</button>':'')+'</div>'}
function renderHome(){const recent=data.games.filter(g=>g.lastPlayed).sort((a,b)=>b.lastPlayed-a.lastPlayed).slice(0,12);
const ups=data.games.filter(g=>g.update&&!g.job);let h='';
if(data.playing.length)h+='<div class="now"><small>Playing now</small><b>'+esc(data.playing.join(', '))+'</b></div>';
if(recent.length)h+='<h2>Jump back in</h2><div class="row">'+recent.map(g=>card(g,1)).join('')+'</div>';
if(data.downloads.length)h+='<h2>Downloading</h2>'+data.downloads.slice(0,3).map(dlRow).join('');
if(ups.length)h+='<h2>Updates ready</h2><div class="row">'+ups.map(g=>card(g,1)).join('')+'</div>';
const d=data.disk;if(d&&d.total)h+='<h2>Space for games</h2><div class="card"><div class="disk"><i style="width:'+(100-100*d.free/d.total).toFixed(1)+'%"></i></div><span class="muted">'+gb(d.free)+' free of '+gb(d.total)+'</span></div>';
const n=data.games.length,inst=data.games.filter(g=>g.installed).length,t=data.games.reduce((a,g)=>a+g.playtime,0);
h+='<h2>Your library</h2><div class="card"><b>'+n+'</b> games · <b>'+inst+'</b> installed · <b>'+hrs(t)+'</b> played</div>';
$('home').innerHTML=h;wire($('home'));$('home').querySelectorAll('[data-c]').forEach(x=>x.onclick=()=>act('cancel',x.dataset.c))}
const FILTERS=[['','All'],['inst','Installed'],['not','Not installed'],['upd','Updates'],['played','Played']],SORTS=[['az','A–Z'],['recent','Recent'],['most','Most played']];
function chips(id,list,cur,fn){$(id).innerHTML=list.map(([v,l])=>'<button class="chip'+(v===cur?' on':'')+'" data-v="'+v+'">'+l+'</button>').join('');$(id).querySelectorAll('.chip').forEach(x=>x.onclick=()=>fn(x.dataset.v))}
function renderLib(){chips('fchips',FILTERS,filt,v=>{filt=v;renderLib()});chips('schips',SORTS,sort,v=>{sort=v;renderLib()});
const q=$('q').value.trim().toLowerCase();let gs=data.games.filter(g=>(!q||g.title.toLowerCase().includes(q))&&
(!filt||(filt==='inst'&&g.installed)||(filt==='not'&&!g.installed)||(filt==='upd'&&g.update)||(filt==='played'&&g.playtime>0)));
if(sort==='recent')gs=gs.slice().sort((a,b)=>b.lastPlayed-a.lastPlayed);if(sort==='most')gs=gs.slice().sort((a,b)=>b.playtime-a.playtime);
$('grid').innerHTML=gs.length?gs.map(card).join(''):'<div class="empty">No games here</div>';wire($('grid'))}
function renderDls(){$('dls').innerHTML=data.downloads.length?'<h2>Downloads</h2>'+data.downloads.map(dlRow).join(''):'<div class="empty">Nothing downloading. Install a game from the Library and it shows here.</div>';
$('dls').querySelectorAll('[data-c]').forEach(x=>x.onclick=()=>act('cancel',x.dataset.c))}
function sheet(key){open=key;const g=data.games.find(x=>x.key===key);if(!g){$('sheet').style.display='none';open=null;return}
let b='';if(g.job)b='<button class="btn ghost" data-a="cancel">Cancel '+esc(g.job.toLowerCase())+'</button>';
else if(g.installed&&g.update)b='<button class="btn" data-a="update">Update</button>';
else if(!g.installed&&g.canInstall)b='<button class="btn" data-a="install">Install now</button><button class="btn ghost" data-a="tonight">'+(g.tonight?'Installing tonight ✓ (tap to undo)':'Install tonight')+'</button>';
else if(!g.installed)b='<p class="muted">Install this one from its own store app.</p>';
else b='<p class="muted">Ready to play on your PC.</p>';
$('sbody').innerHTML='<div class="hd"><img src="'+esc(g.cover)+'" alt=""><div><h3>'+esc(g.title)+'</h3><div class="muted">'+esc(g.store)+'</div><div class="muted">'+esc(status(g))+'</div></div></div>'+
'<div class="facts"><div><small>Played</small>'+hrs(g.playtime)+'</div><div><small>Last played</small>'+ago(g.lastPlayed)+'</div></div>'+
(g.job?'<progress max="100" value="'+Math.max(0,g.progress)+'"></progress>':'')+b;
$('sbody').querySelectorAll('[data-a]').forEach(x=>x.onclick=()=>act(x.dataset.a,key));$('sheet').style.display='block'}
$('sheet').onclick=e=>{if(e.target.id==='sheet'){$('sheet').style.display='none';open=null}};
function show(t){if(t==='remote'){location.href='/';return}tab=t;document.querySelectorAll('nav button').forEach(b=>b.classList.toggle('on',b.dataset.t===t));
['home','lib','dls'].forEach(s=>$(s).style.display=s===t?'':'none');$('lbar').style.display=t==='lib'?'':'none';
$('ttl').textContent={home:'Cornerplay',lib:'Library',dls:'Downloads'}[t];history.replaceState(null,'',t==='home'?'/web':'/web#'+t);render();scrollTo(0,0)}
document.querySelectorAll('nav button').forEach(b=>b.onclick=()=>show(b.dataset.t));
function render(){const n=data.downloads.length;$('dln').style.display=n?'':'none';$('dln').textContent=n;
if(tab==='home')renderHome();else if(tab==='lib')renderLib();else renderDls();if(open)sheet(open)}
async function load(){try{const r=await fetch('/web/api/games');if((r.headers.get('content-type')||'').startsWith('text/html')){location.reload();return}
data=await r.json();$('offl').style.display='none';try{localStorage.setItem('cp-last',JSON.stringify(data))}catch(e){}render()}catch(e){$('offl').style.display='block'}}
try{const c=JSON.parse(localStorage.getItem('cp-last')||'null');if(c){data=c;render()}}catch(e){}
$('q').oninput=renderLib;if(['lib','dls'].includes(location.hash.slice(1)))show(location.hash.slice(1));load();setInterval(()=>{if(!document.hidden)load()},5000);document.addEventListener('visibilitychange',()=>{if(!document.hidden)load()});
</script></body></html>"""
