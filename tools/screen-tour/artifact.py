#!/usr/bin/env python3
"""Turn the built super document into the interactive review artifact.

Reads docs/screen-tour/index.html (from build.py) and writes
docs/screen-tour/review.html with a suggestion layer: every screenshot, design board,
kit page, clip and finding gets a "Suggest" button, and a Live motion
section plays the recordings in docs/screen-tour/motion/. Suggestions are saved in the
artifact's database (collection "suggestions"), so Claude can read them back.

    python3 tools/screen-tour/artifact.py

Publish it as index.html, with screens/, design/, kit/, motion/ and live/ beside it.
"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "docs/screen-tour/index.html"

CSS = r"""
<meta name="claude:search" content="An interactive design review of the Purrperty iOS app: every screen, design board, shared component and user flow, with findings. Real recordings of the app's motion play in phone frames, with speed controls and chapters. Reviewers click Suggest on any screenshot or clip, place a pin on it and write a change request; all suggestions collect in a side panel to filter, resolve or jump to. Styled like a manga page with ink-edged cards.">
<style>
.sg-btn{font:600 12.5px/1 -apple-system,system-ui,sans-serif;display:inline-flex;align-items:center;gap:6px;min-height:32px;padding:0 12px;margin-top:8px;border:2px solid var(--ink);border-radius:999px;background:#fff;color:var(--ink);cursor:pointer;box-shadow:2px 2px 0 var(--ink)}
.sg-btn:hover{background:var(--gold)} .sg-btn:focus-visible,.sg-x:focus-visible,#sg-fab:focus-visible{outline:3px solid var(--red);outline-offset:2px}
.sg-btn .n[hidden]{display:none!important}
.sg-btn .n{display:inline-block;background:var(--red);color:#fff;border-radius:999px;padding:2px 7px;font-size:11px}
.sg-host{position:relative} .sg-pin{position:absolute;width:22px;height:22px;margin:-11px 0 0 -11px;border-radius:50%;background:var(--red);color:#fff;border:2px solid #fff;box-shadow:0 0 0 2px var(--ink);font:700 11px/18px system-ui;text-align:center;pointer-events:none}
.sg-pin.done{background:var(--mint)}
.sg-list{margin:8px 0 0;padding:0;list-style:none;font-size:12.5px}
.sg-list li{background:#fff;border:1.5px solid var(--ink);border-radius:10px;padding:6px 8px;margin-top:6px}
.sg-list li.done{opacity:.6} .sg-list li.done p{text-decoration:line-through}
.sg-list p{margin:0;white-space:pre-wrap;overflow-wrap:anywhere} .sg-meta{color:var(--sub);font-size:11.5px}
.sg-kind{font-weight:700;font-size:10.5px;padding:1px 6px;border-radius:999px;border:1.2px solid var(--ink);margin-right:4px}
.k-change{background:#FFF1CC}.k-bug{background:#FFE3DE}.k-idea{background:#DDEEFF}.k-copy{background:#EFE3FF}
#sg-fab{position:fixed;right:20px;bottom:20px;z-index:8;font:700 15px system-ui;min-height:48px;padding:0 20px;border:2.5px solid var(--ink);border-radius:999px;background:var(--red);color:#fff;box-shadow:4px 4px 0 var(--ink);cursor:pointer}
#sg-state{position:fixed;left:20px;bottom:20px;z-index:8;font-size:12.5px;background:#fff;border:2px solid var(--ink);border-radius:12px;padding:6px 10px;max-width:340px;display:none}
dialog{border:3px solid var(--ink);border-radius:20px;padding:0;box-shadow:6px 6px 0 var(--ink);max-width:min(940px,96vw);width:100%;color:var(--ink);background:var(--paper)}
dialog::backdrop{background:rgba(20,10,8,.6)}
.sg-dlg{display:grid;grid-template-columns:minmax(0,300px) minmax(0,1fr);gap:20px;padding:20px}
.sg-dlg.noimg{grid-template-columns:minmax(0,1fr)}
.sg-shot{position:relative;align-self:start;cursor:crosshair} .sg-shot img{width:100%;display:block;border-radius:12px;border:2px solid var(--ink)}
.sg-dlg h4{margin:0 0 2px;font-size:19px} .sg-dlg label{display:block;font-weight:600;font-size:13px;margin-top:12px}
.sg-dlg textarea{width:100%;min-height:130px;font:16px/1.45 system-ui;padding:10px;border:2px solid var(--ink);border-radius:12px;background:#fff;color:var(--ink)}
.sg-kinds{display:flex;flex-wrap:wrap;gap:6px;margin-top:6px}
.sg-kinds button{min-height:40px;padding:0 14px;border:2px solid var(--ink);border-radius:999px;background:#fff;font:600 13px system-ui;color:var(--ink);cursor:pointer}
.sg-kinds button[aria-pressed=true]{background:var(--ink);color:#fff}
.sg-actions{display:flex;gap:10px;justify-content:flex-end;margin-top:14px;flex-wrap:wrap}
.sg-actions button{min-height:44px;padding:0 18px;border:2.5px solid var(--ink);border-radius:999px;font:700 14px system-ui;cursor:pointer;background:#fff;color:var(--ink)}
.sg-actions .go{background:var(--red);color:#fff;box-shadow:3px 3px 0 var(--ink)}
.sg-hint{color:var(--sub);font-size:12.5px;margin:6px 0 0}
#sg-panel{position:fixed;top:0;right:0;bottom:0;width:min(440px,100vw);z-index:10;background:var(--paper);border-left:3px solid var(--ink);box-shadow:-6px 0 0 rgba(43,23,18,.15);transform:translateX(105%);transition:transform .2s;display:flex;flex-direction:column}
#sg-panel.on{transform:none}
#sg-panel header{position:static;padding:16px 18px 10px;background:var(--cream)} #sg-panel h3{margin:0;border:0;font-size:20px}
.sg-x{position:absolute;top:12px;right:12px;width:44px;height:44px;border:2px solid var(--ink);border-radius:50%;background:#fff;font:700 18px system-ui;cursor:pointer;color:var(--ink)}
.sg-filters{display:flex;gap:6px;flex-wrap:wrap;margin-top:8px}
.sg-filters button{min-height:34px;padding:0 12px;border:2px solid var(--ink);border-radius:999px;background:#fff;font:600 12.5px system-ui;cursor:pointer;color:var(--ink)}
.sg-filters button[aria-pressed=true]{background:var(--ink);color:#fff}
#sg-all{overflow:auto;padding:4px 18px 30px;flex:1} #sg-all li{cursor:default}
.sg-row{display:flex;gap:8px;margin-top:6px;flex-wrap:wrap} .sg-row button{min-height:32px;padding:0 10px;border:1.5px solid var(--ink);border-radius:999px;background:#fff;font:600 12px system-ui;cursor:pointer;color:var(--ink)}
.sg-where{font-weight:700;font-size:12.5px;color:var(--ink);background:none;border:0;padding:0;cursor:pointer;text-decoration:underline;text-align:start}
.sg-empty{color:var(--sub);padding:20px 0}
.sg-flash{animation:sgf 1.4s} @keyframes sgf{0%,60%{box-shadow:0 0 0 6px var(--gold)}}
@media (prefers-reduced-motion:reduce){#sg-panel{transition:none}.sg-flash{animation:none;outline:4px solid var(--gold)}}
@media(max-width:700px){.sg-dlg{grid-template-columns:minmax(0,1fr)}.sg-shot{max-width:240px}}
</style>
"""

BODY = r"""
<button id="sg-fab" type="button">Suggestions <span id="sg-count">0</span></button>
<div id="sg-state" role="status"></div>
<dialog id="sg-dlg" aria-labelledby="sg-title"><form method="dialog" class="sg-dlg" id="sg-form">
 <div class="sg-shot" id="sg-shot"><img alt=""><span class="sg-pin" id="sg-newpin" hidden>+</span></div>
 <div>
  <h4 id="sg-title"></h4><p class="sg-hint" id="sg-where"></p>
  <p class="sg-hint" id="sg-pinhint">Tap the screenshot to pin the exact spot (optional).</p>
  <label>What kind?</label>
  <div class="sg-kinds" id="sg-kinds"><button type="button" data-k="change" aria-pressed="true">Change</button><button type="button" data-k="bug">Bug</button><button type="button" data-k="idea">Idea</button><button type="button" data-k="copy">Wording</button></div>
  <label for="sg-text">Your suggestion</label>
  <textarea id="sg-text" required placeholder="e.g. Make the Pay button bigger and move it above the fold"></textarea>
  <div class="sg-actions"><button type="button" id="sg-cancel">Cancel</button><button type="submit" class="go" id="sg-save">Save suggestion</button></div>
  <ul class="sg-list" id="sg-existing"></ul>
 </div>
</form></dialog>
<aside id="sg-panel" aria-label="All suggestions"><header><h3>Suggestions</h3><button class="sg-x" id="sg-close" type="button" aria-label="Close">×</button>
 <div class="sg-filters" id="sg-filters"><button type="button" data-f="open" aria-pressed="true">Open</button><button type="button" data-f="done" aria-pressed="false">Done</button><button type="button" data-f="all" aria-pressed="false">All</button></div></header>
 <ul class="sg-list" id="sg-all"></ul></aside>
<script>{
const $=s=>document.querySelector(s), esc=v=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const KINDS={change:"Change",bug:"Bug",idea:"Idea",copy:"Wording"};
const targets=new Map(); let items=[], db=null, ready=false, filter="open", cur=null, pin=null, kind="change";
const sectionOf=el=>{let n=el;while(n&&n.previousElementSibling!==undefined){let p=n;while(p=p.previousElementSibling){if(/^H[23]$/.test(p.tagName))return p.textContent.trim()}n=n.parentElement;if(!n||n.tagName==="BODY")break}return""};
function add(key,label,host,img,anchor){if(!key||targets.has(key))return;const b=document.createElement("button");b.type="button";b.className="sg-btn";b.innerHTML='Suggest<span class="n" hidden></span>';const ul=document.createElement("ul");ul.className="sg-list";anchor.append(b,ul);if(img){img.parentElement.classList.add("sg-host")}targets.set(key,{key,label,host,img,btn:b,ul,section:sectionOf(host)});b.onclick=()=>openDlg(key)}
document.querySelectorAll("figure").forEach((f,i)=>{const img=f.querySelector("img");const cap=f.querySelector("figcaption")||f;const label=(f.querySelector("figcaption b")||{}).textContent||img?.alt||"Figure";const key=f.id||"fig-"+(img?img.getAttribute("src").split("/").pop().replace(/\.\w+$/,""):i);add(key,label,f,img,cap)});
document.querySelectorAll(".kitpages img, .wide img").forEach(img=>{if(img.closest("figure"))return;const w=document.createElement("div");w.style.display="inline-block";img.replaceWith(w);w.append(img);const key="img-"+img.getAttribute("src").split("/").pop().replace(/\.\w+$/,"");add(key,img.alt||key,w,img,w)});
document.querySelectorAll("#findings ~ table tr, table tr").forEach(tr=>{const td=tr.querySelector("td");if(!td)return;const id=td.textContent.trim();if(!/^[A-Z]\d+[a-z]?$/.test(id))return;const last=tr.lastElementChild;add("finding-"+id,"Finding "+id+": "+(tr.children[3]?.firstChild?.textContent.trim().slice(0,70)||""),tr,null,last)});
document.querySelectorAll(".flow").forEach((fl,i)=>{const h=fl.previousElementSibling;const label=h&&/^H[34]$/.test(h.tagName)?h.textContent.trim():"Flow "+(i+1);const d=document.createElement("div");fl.after(d);add("flow-"+i,"Flow: "+label,fl,null,d)});
document.querySelectorAll("h2.part").forEach(h=>{const d=document.createElement("div");h.after(d);add("part-"+h.id,"Section: "+h.textContent.trim(),h,null,d)});

const dlg=$("#sg-dlg"), shot=$("#sg-shot"), np=$("#sg-newpin");
function setKind(k){kind=k;document.querySelectorAll("#sg-kinds button").forEach(b=>b.setAttribute("aria-pressed",b.dataset.k===k))}
$("#sg-kinds").onclick=e=>{const b=e.target.closest("button");if(b)setKind(b.dataset.k)};
function openDlg(key){cur=targets.get(key);pin=null;np.hidden=true;setKind("change");$("#sg-text").value="";$("#sg-title").textContent=cur.label;$("#sg-where").textContent=cur.section;
 const has=!!cur.img;$("#sg-form").classList.toggle("noimg",!has);shot.hidden=!has;$("#sg-pinhint").hidden=!has;if(has)shot.querySelector("img").src=cur.img.src;
 shot.querySelectorAll(".sg-pin.old").forEach(p=>p.remove());const mine=items.filter(s=>s.target===key);mine.forEach((s,i)=>{if(s.x==null)return;const p=document.createElement("span");p.className="sg-pin old"+(s.status==="done"?" done":"");p.style.left=s.x+"%";p.style.top=s.y+"%";p.textContent=i+1;shot.append(p)});
 $("#sg-existing").innerHTML=mine.map((s,i)=>li(s,i+1,false)).join("");
 if(!db){state(ready?"Saving isn't available here: sign in to claude.ai and open the artifact there.":"Still connecting; you can type now and save in a moment.")}
 dlg.showModal();setTimeout(()=>$("#sg-text").focus(),30)}
shot.onclick=e=>{const r=shot.querySelector("img").getBoundingClientRect();pin={x:+((e.clientX-r.left)/r.width*100).toFixed(1),y:+((e.clientY-r.top)/r.height*100).toFixed(1)};if(pin.x<0||pin.x>100||pin.y<0||pin.y>100){pin=null;return}np.hidden=false;np.style.left=pin.x+"%";np.style.top=pin.y+"%"};
$("#sg-cancel").onclick=()=>dlg.close();
$("#sg-form").onsubmit=async e=>{e.preventDefault();const text=$("#sg-text").value.trim();if(!text||!cur)return;if(!db){state("Not saved: the suggestion store isn't connected in this view.");return}
 const btn=$("#sg-save");btn.disabled=true;btn.textContent="Saving…";
 const doc={target:cur.key,label:cur.label,section:cur.section,kind,text,status:"open",x:pin?pin.x:null,y:pin?pin.y:null,image:cur.img?cur.img.getAttribute("src"):null,at:(cur.host.querySelector("video")||{}).currentTime??null,createdAt:new Date().toISOString()};
 try{await db.collection("suggestions").add(doc);dlg.close();state("Saved. Claude can read it from here.",3000)}catch(err){state("Couldn't save ("+(err&&err.code||"error")+"). Try again.")}finally{btn.disabled=false;btn.textContent="Save suggestion"}};

function li(s,n,full){const when=s.createdAt?new Date(s.createdAt).toLocaleString([], {month:"short",day:"numeric",hour:"numeric",minute:"2-digit"}):"";
 return `<li class="${s.status==="done"?"done":""}" data-id="${esc(s.id)}">${full?`<button class="sg-where" data-go="${esc(s.target)}">${esc(s.label)}</button><br>`:""}<span class="sg-kind k-${esc(s.kind)}">${esc(KINDS[s.kind]||s.kind)}</span>${s.x!=null?`<span class="sg-meta">pin ${n} · </span>`:""}${s.at!=null?`<span class="sg-meta">at ${Math.floor(s.at/60)}:${String(Math.floor(s.at%60)).padStart(2,"0")} · </span>`:""}<span class="sg-meta">${esc(when)}</span><p>${esc(s.text)}</p>${s.reply?`<p class="sg-meta">Claude: ${esc(s.reply)}</p>`:""}
 ${db?`<div class="sg-row"><button data-act="toggle">${s.status==="done"?"Reopen":"Mark done"}</button><button data-act="del">Delete</button></div>`:""}</li>`}
function render(){const by={};items.forEach(s=>(by[s.target]=by[s.target]||[]).push(s));
 targets.forEach(t=>{const mine=by[t.key]||[];const open=mine.filter(s=>s.status!=="done").length;const n=t.btn.querySelector(".n");n.hidden=!mine.length;n.textContent=open||"✓";
  t.ul.innerHTML=mine.map((s,i)=>li(s,i+1,false)).join("");
  if(t.img&&t.img.offsetWidth){const h=t.img.parentElement;h.querySelectorAll(":scope > .sg-pin").forEach(p=>p.remove());mine.forEach((s,i)=>{if(s.x==null)return;const p=document.createElement("span");p.className="sg-pin"+(s.status==="done"?" done":"");p.style.left=(t.img.offsetLeft+t.img.offsetWidth*s.x/100)+"px";p.style.top=(t.img.offsetTop+t.img.offsetHeight*s.y/100)+"px";p.textContent=i+1;h.append(p)})}});
 const open=items.filter(s=>s.status!=="done").length;$("#sg-count").textContent=open;
 const list=items.filter(s=>filter==="all"||(filter==="done"?s.status==="done":s.status!=="done")).sort((a,b)=>(b.createdAt||"").localeCompare(a.createdAt||""));
 $("#sg-all").innerHTML=list.length?list.map(s=>li(s,(by[s.target]||[]).indexOf(s)+1,true)).join(""):`<li class="sg-empty" style="border:0;background:none">${items.length?"Nothing here.":"No suggestions yet. Press Suggest under any screenshot, board, flow or finding."}</li>`}
document.addEventListener("click",async e=>{const go=e.target.closest("[data-go]");if(go){const t=targets.get(go.dataset.go);if(t){$("#sg-panel").classList.remove("on");t.host.scrollIntoView({block:"center"});t.host.classList.remove("sg-flash");void t.host.offsetWidth;t.host.classList.add("sg-flash")}return}
 const a=e.target.closest("[data-act]");if(!a||!db)return;const id=a.closest("li").dataset.id;const s=items.find(x=>x.id===id);if(!s)return;
 try{if(a.dataset.act==="del"){if(a.dataset.sure){await db.doc("suggestions/"+id).delete()}else{a.dataset.sure=1;a.textContent="Tap again to delete";return}}else{await db.doc("suggestions/"+id).update({status:s.status==="done"?"open":"done"})}}catch(err){state("Couldn't update ("+(err&&err.code||"error")+").")}});
$("#sg-fab").onclick=()=>$("#sg-panel").classList.toggle("on");$("#sg-close").onclick=()=>$("#sg-panel").classList.remove("on");
$("#sg-filters").onclick=e=>{const b=e.target.closest("button");if(!b)return;filter=b.dataset.f;document.querySelectorAll("#sg-filters button").forEach(x=>x.setAttribute("aria-pressed",x===b));render()};
document.addEventListener("keydown",e=>{if(e.key==="Escape")$("#sg-panel").classList.remove("on")});
let st;function state(m,ms){const el=$("#sg-state");el.textContent=m;el.style.display=m?"block":"none";clearTimeout(st);if(ms)st=setTimeout(()=>el.style.display="none",ms)}
const ro=new ResizeObserver(()=>render());ro.observe(document.body);
render();
(async()=>{let timer=setTimeout(()=>state("Suggestions can't be reached yet; they'll appear when the connection answers."),10000);
 try{db=await (window.claude&&window.claude.use?window.claude.use("db"):null)}catch(e){db=null}ready=true;
 if(!db){clearTimeout(timer);state("Viewing only: open this page on claude.ai, signed in, to save suggestions.",8000);return}
 db.collection("suggestions").onSnapshot(snap=>{if(!snap.metadata.fromCache){clearTimeout(timer);state("")}items=snap.docs.map(d=>({id:d.id,...d.data()}));render()},err=>{clearTimeout(timer);state("Suggestions stopped syncing ("+err.code+"). Reload to reconnect.")})})();
}</script>
"""


# ---------------------------------------------------------------- motion
# Real recordings from the simulator (docs/screen-tour/motion/*.mp4).
# (file, title, note, related screenshot ids, chapters)
MOTION = [
  ("Arriving", [
    ("launch-first", "Launch", "Red drop, Purr pops in, six-dot loader, the logo tile, then the welcome screen's drifting cards.", ["02-launch-purr-pop", "02a-launch-drop", "02b-launch-logo", "01-launch-returning-user", "03-welcome"], []),
    ("welcome-paw", "Hold the paw → fly-over", "Holding the paw fills it, then the 3D Toronto fly-over builds a building floor by floor and hands over to the quiz.", ["03-welcome", "03a-intro-flyover-1", "03b-intro-flyover-2"], []),
    ("onboarding", "The whole onboarding scene", "Played by the autopilot: Purr, the progress tube and the button stay put while each answer changes the colour, staging and Purr's mood.", ["04-onb-who-are-you", "05-onb-how-many-units", "06-onb-biggest-headache", "07-onb-goal", "08-onb-make-it-yours-light", "08a-onb-make-it-yours-dark", "09-onb-building", "09a-onb-building-meow", "09b-onb-unlocked", "09c-onb-create-account"], []),
  ]),
  ("Home and the map", [
    ("home-load", "Home loads", "Pencil-sketch skeleton and 'One sec, sketching your day', then the day; 'Paid in full' arrives once a month.", ["20-home-top", "20b-paid-in-full"], []),
    ("home-scroll", "Scrolling the day", "Week strip, quick actions and the day plan scroll up in glass; the header shrinks into a chip.", ["21-home-scroll1", "22-home-scroll2"], []),
    ("home-map", "Explore the map", "Open map, pick the Rented gauge on the toe rail (lens badges on every home), then a pin: the camera flies down to the building in 3D.", ["25-home-map", "26-home-map-lens", "27-home-property-popup"], []),
    ("property-zoom", "Into a property", "From the popup into the property page.", ["42-property-detail"], []),
    ("tab-bar", "Paw tab bar", "Switching tabs: the liquid highlight and Purr's line per tab. Note Properties and Messages show their empty-state copy for a moment (finding R5).", ["40-properties-list", "80-messages-inbox", "30-maintenance-inbox", "90-search"], []),
    ("home-loading-flash", "Loading shows the empty state", "Evidence for R5: Home says 'Add your first home… $0' for about eight seconds before the real day counts up.", ["20-home-top"], []),
  ]),
  ("Repairs", [
    ("maintenance-tabs-open", "Tabs and opening a repair", "The cat-ear tab moves to In Progress; a repair opens with a zoom and a sketch skeleton.", ["30-maintenance-inbox", "30a-maintenance-inbox-scroll", "31-maintenance-detail"], []),
    ("repair-slide", "Slide to finish", "Drag the paw: the track fills green and ticks, the workflow jumps to Done and the rating appears. The DONE paw stamp never shows (finding R3).", ["31-maintenance-detail", "31b-maintenance-detail-scroll2"], []),
    ("repair-rating", "Rating the repair", "Paw rating: 'NICE!' at four, 'PURRFECT!' at five.", ["31-maintenance-detail"], []),
  ]),
  ("Money", [
    ("rent-record", "Record a payment → rent jar", "Owing filter, the tenant's account, Record Payment (radio 'POP'), save: the rent jar fills with paw coins and Purr gets coin eyes.", ["60-rent-roll", "61-tenant-ledger", "62-record-payment"], []),
  ]),
  ("Messages and search", [
    ("messages-mark-read", "Hold to mark all read", "ChargeHoldButton: hold to charge, release to fire; Purr goes from alarmed to content.", ["80-messages-inbox"], []),
    ("chat-send", "Sending a message", "The urgent message is a shout bubble; Purr offers 'Start repair'; a reply bubble and typing dots.", ["81-chat-thread"], []),
    ("search", "Search", "Purr's stage folds away while you type, results group by kind; switching tabs brings Purr back with 'Found 19!'.", ["90-search", "90a-search-typing", "90b-search-results"], []),
  ]),
  ("Effects, controls and settings", [
    ("sakuga-controls", "All twelve Sakuga controls", "The shared controls, each with its effect: POW, SPLISH, ZOOM, PURRR, MEOW, NICE…", [], [("Buttons", 2), ("Toggle", 10), ("Slider", 15), ("Checkbox", 18), ("Radio", 22), ("Text input", 26), ("Tabs", 29), ("Progress", 34), ("Rating", 40), ("Toast", 45)]),
    ("purr-looks", "Purr's look", "Picking Puff, Original and Classic by the name under each tile (tapping the picture doesn't select: finding R4).", ["10x-settings-appearance"], []),
    ("theme-switch", "Theme", "Dark and back to System: the whole screen switches instantly.", ["10x-settings-appearance", "08a-onb-make-it-yours-dark"], []),
  ]),
  ("Tenant and vendor portals", [
    ("tenant-home", "Tenant home and trophies", "Toss Purr a key, scroll to the trophies, open the trophy room: medals turn and Purr wears his unlocked headphones.", ["120-tenant-home", "120a-tenant-home-scroll", "125-tenant-rewards"], []),
    ("tenant-tabs", "Tenant tabs", "Rent, Home Guide, Messages and Home, with the same paw bar as the main app.", ["121-tenant-requests", "123-tenant-guide", "124-tenant-payments", "127-tenant-messages"], []),
    ("tenant-sign", "Hold to sign", "Ink floods the button as you hold, then SIGNED! with confetti. (Recorded just before a fix: the form no longer shows through.)", ["129-tenant-sign-document"], []),
    ("vendor-book", "Vendor books a visit", "Jobs, open the urgent one, Book Visit (with the Ontario entry-notice line), confirm: status becomes Visit booked.", ["130-vendor-jobs", "132-vendor-job-booked", "134-vendor-book-visit"], []),
  ]),
]
FLOW_CLIPS = {
  "First launch: a new owner": ["launch-first", "welcome-paw", "onboarding"],
  "Returning and signing in": ["launch-first"],
  "A repair, end to end": ["maintenance-tabs-open", "repair-slide", "repair-rating", "vendor-book"],
  "Rent": ["rent-record"],
  "Messages": ["messages-mark-read", "chat-send"],
}

def esc(t):
    import html as h
    return h.escape(str(t), quote=True)

def motion_section():
    n = sum(len(c) for _, c in MOTION)
    out = ['<h2 class="part" id="motion">Live motion</h2>',
           f'<p class="lede">{n} real recordings from the app (debug build, iPhone 18 Pro simulator, demo data). They play when they scroll into view; tap a clip to pause, or change the speed. Every screenshot with a clip has a <b>Watch it move</b> button. Suggest works here too and notes the second you paused on.</p>']
    for group, clips in MOTION:
        out.append(f'<h3>{esc(group)}</h3><div class="clips">')
        for f, title, note, screens, chapters in clips:
            ch = "".join(f'<button type="button" data-seek="{t}">{esc(lbl)}</button>' for lbl, t in chapters)
            links = "".join(f'<a href="#{esc(sid)}">{esc(sid)}</a>' for sid in screens[:4])
            out.append(
              f'<figure id="m-{f}" class="clip"><div class="phone"><video src="motion/{f}.mp4" poster="motion/{f}.jpg" muted loop playsinline preload="none"></video></div>'
              f'<figcaption><b>{esc(title)}</b><span>{esc(note)}</span>'
              f'<div class="mctl"><button type="button" data-act="play">Pause</button><button type="button" data-rate="0.5">½×</button><button type="button" data-rate="1" aria-pressed="true">1×</button><button type="button" data-act="restart">Restart</button></div>'
              + (f'<div class="chap">{ch}</div>' if ch else "")
              + (f'<div class="rel">Screens: {links}</div>' if links else "")
              + '</figcaption></figure>')
        out.append('</div>')
    return "\n".join(out)

MOTION_CSS = r"""
<style>
.clips{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:22px;margin-top:14px}
.phone{background:var(--ink);border-radius:34px;padding:8px;box-shadow:4px 4px 0 #FFB3A6}
.phone video{width:100%;display:block;border-radius:27px;background:#FFF6EC;aspect-ratio:360/782;cursor:pointer}
.mctl,.chap{display:flex;flex-wrap:wrap;gap:6px;margin-top:8px}
.mctl button,.chap button,.watch{min-height:36px;padding:0 12px;border:2px solid var(--ink);border-radius:999px;background:#fff;color:var(--ink);font:600 12.5px system-ui;cursor:pointer}
.mctl button[aria-pressed=true],.chap button.on{background:var(--ink);color:#fff}
.chap button{min-height:32px;font-size:12px;padding:0 10px}
.rel{font-size:12px;color:var(--sub);margin-top:8px;display:flex;flex-wrap:wrap;gap:6px}.rel a{color:var(--red)}
.watch{margin:8px 8px 0 0;background:var(--gold)}
figure.live img{display:none} figure .inline{width:100%;border-radius:10px;display:block;background:#FFF6EC}
.motion-callout{display:inline-flex;margin-top:10px}
.flowclips{display:flex;flex-wrap:wrap;gap:8px;margin:-6px 0 12px}
.flowclips a{font:600 13px system-ui;padding:8px 14px;border:2px solid var(--ink);border-radius:999px;background:var(--gold);color:var(--ink);text-decoration:none;box-shadow:2px 2px 0 var(--ink)}
.mctl button:focus-visible,.chap button:focus-visible,.watch:focus-visible,.flowclips a:focus-visible{outline:3px solid var(--red);outline-offset:2px}
</style>
"""

def motion_js():
    import json
    clips = {f: {"t": title, "s": screens} for _, cl in MOTION for f, title, _, screens, _ in cl}
    return r"""<script>{
const CLIPS=""" + json.dumps(clips).replace("<", "\\u003c") + r""", FLOWS=""" + json.dumps(FLOW_CLIPS).replace("<", "\\u003c") + r""";
const reduce=matchMedia("(prefers-reduced-motion: reduce)").matches;
const io=new IntersectionObserver(es=>es.forEach(e=>{const v=e.target;if(e.isIntersecting){if(!reduce&&!v.dataset.paused){v.preload="auto";v.play().catch(()=>{})}}else v.pause()}),{threshold:.35});
function label(v){const b=v.closest("figure").querySelector('[data-act=play]');if(b)b.textContent=v.paused?"Play":"Pause"}
document.querySelectorAll(".clip video").forEach(v=>{io.observe(v);v.onplay=v.onpause=()=>label(v);if(reduce){v.dataset.paused=1;label(v)}
 v.onclick=()=>{if(v.paused){delete v.dataset.paused;v.play()}else{v.dataset.paused=1;v.pause()}}});
document.addEventListener("click",e=>{const b=e.target.closest(".mctl button,.chap button");if(!b)return;const fig=b.closest("figure"),v=fig.querySelector("video");
 if(b.dataset.act==="play"){v.click()}else if(b.dataset.act==="restart"){v.currentTime=0;delete v.dataset.paused;v.play()}
 else if(b.dataset.rate){v.playbackRate=+b.dataset.rate;fig.querySelectorAll("[data-rate]").forEach(x=>x.setAttribute("aria-pressed",x===b))}
 else if(b.dataset.seek){v.currentTime=+b.dataset.seek;delete v.dataset.paused;v.play();fig.querySelectorAll(".chap button").forEach(x=>x.classList.toggle("on",x===b))}});
const chapV=document.querySelector("#m-sakuga-controls video");if(chapV){const bs=[...document.querySelectorAll("#m-sakuga-controls .chap button")];chapV.ontimeupdate=()=>{let cur=null;bs.forEach(b=>{if(chapV.currentTime>=+b.dataset.seek)cur=b});bs.forEach(b=>b.classList.toggle("on",b===cur))}}
// "Watch it move" on every screenshot that has a clip
const byScreen={};Object.entries(CLIPS).forEach(([f,c])=>c.s.forEach(id=>(byScreen[id]=byScreen[id]||[]).push(f)));
Object.entries(byScreen).forEach(([id,fs])=>{const fig=document.getElementById(id);if(!fig||fig.classList.contains("clip"))return;const cap=fig.querySelector("figcaption");if(!cap)return;
 const f=fs[0];const b=document.createElement("button");b.type="button";b.className="watch";b.textContent="Watch it move";cap.prepend(b);
 b.onclick=()=>{const img=fig.querySelector("img");let v=fig.querySelector("video.inline");
  if(fig.classList.toggle("live")){if(!v){v=document.createElement("video");v.className="inline";v.src="motion/"+f+".mp4";v.poster="motion/"+f+".jpg";v.muted=true;v.loop=true;v.playsInline=true;v.controls=true;img.after(v)}v.style.display="block";v.play().catch(()=>{});b.textContent="Show screenshot"}
  else{if(v){v.pause();v.style.display="none"}b.textContent="Watch it move"}};
 if(fs.length>1||true){const a=document.createElement("a");a.href="#m-"+f;a.textContent="See the clip: "+CLIPS[f].t;a.style.cssText="display:block;font-size:12px;margin-top:6px;color:var(--red)";cap.append(a)}});
// Flows: play buttons under each flow that has clips
document.querySelectorAll(".flow").forEach(fl=>{let h=fl.previousElementSibling;while(h&&!/^H3$/.test(h.tagName))h=h.previousElementSibling;const fs=h&&FLOWS[h.textContent.trim()];if(!fs)return;
 const d=document.createElement("div");d.className="flowclips";d.innerHTML=fs.map(f=>`<a href="#m-${f}">Watch: ${CLIPS[f].t.replace(/[&<>"]/g,"")}</a>`).join("");fl.after(d)});
}</script>"""

LIVE_BOARDS = {"Main": (2270, 900), "Marks": (2270, 720), "Effects": (2270, 900), "TabBar": (358, 112),
               "Home": (390, 1400), "Properties": (390, 1600), "PropertyDetail": (390, 1500), "Maintenance": (390, 1400),
               "RepairDetail": (390, 1500), "Messages": (390, 1400), "Chat": (390, 844), "Search": (390, 1400),
               "Loading": (390, 844), "PaidInFull": (390, 844)}

def live_boards(html):
    """Swap the still design boards for their animated pages (live_boards.py)."""
    import re
    for name, (w, h) in LIVE_BOARDS.items():
        pat = re.compile(r'<img loading="lazy" class="" src="design/%s\.jpg" alt="([^"]*)">' % name)
        m = pat.search(html)
        if not m:
            raise SystemExit(f"no still for {name}")
        alt = m.group(1)
        live = (f'<img loading="lazy" class="still" src="design/{name}.jpg" alt="{alt}" hidden>'
                f'<div class="liveboard"><iframe src="live/{name}.html" title="{alt}, animated" loading="lazy" '
                f'style="aspect-ratio:{w}/{h}"></iframe></div>'
                '<div class="mctl"><button type="button" data-live="pause">Pause motion</button>'
                '<button type="button" data-live="still">Show still</button></div>')
        html = html[:m.start()] + live + html[m.end():]
    return html

LIVE_CSS = r"""
<style>
.liveboard iframe{width:100%;border:2px solid var(--ink);border-radius:12px;display:block;background:#fff}
figure.showstill .liveboard{display:none} figure.showstill img.still{display:block!important}
</style>
"""

LIVE_JS = r"""<script>{
document.addEventListener("click",e=>{const b=e.target.closest("[data-live]");if(!b)return;const fig=b.closest("figure"),fr=fig.querySelector(".liveboard iframe");
 if(b.dataset.live==="pause"){const d=fr.contentDocument&&fr.contentDocument.documentElement;if(!d)return;const p=d.classList.toggle("paused");b.textContent=p?"Play motion":"Pause motion"}
 else{const s=fig.classList.toggle("showstill");b.textContent=s?"Show it moving":"Show still"}});
}</script>"""

def main():
    html = SRC.read_text()
    html = html.replace("<title>Purrperty super document</title>",
                        "<title>Purrperty super document</title>" + CSS, 1)
    # The lightbox click handler must not swallow pin clicks inside the dialog.
    html = html.replace('document.querySelectorAll("main img, .wrap img")',
                        'document.querySelectorAll(".wrap img:not(#sg-dlg img)")', 1)
    html = html.replace("</style></head>", "</style>" + MOTION_CSS + LIVE_CSS + "</head>", 1)
    html = live_boards(html)
    html = html.replace('<a href="#flows">User flows</a>', '<a href="#flows">User flows</a><a href="#motion">Live motion</a>', 1)
    html = html.replace('<h2 class="part" id="screens">', motion_section() + '\n<h2 class="part" id="screens">', 1)
    html = html.replace('<h2 class="part" id="kit">Design kit: the shared components</h2>',
        '<h2 class="part" id="kit">Design kit: the shared components</h2><a class="sg-btn motion-callout" href="#m-sakuga-controls">See the controls move</a>', 1)
    html = html.replace("</body></html>", motion_js() + LIVE_JS + BODY + "</body></html>", 1)
    out = SRC.with_name("review.html")
    out.write_text(html)
    print("wrote", out, len(html), "bytes")

if __name__ == "__main__":
    main()
