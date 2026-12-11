#!/usr/bin/env python3
"""Turn the built super document into the interactive review artifact.

Reads docs/screen-tour/index.html (from build.py) and writes
docs/screen-tour/review.html with a suggestion layer: every screenshot, design board,
kit page and finding gets a "Suggest" button. Suggestions are saved in the
artifact's database (collection "suggestions"), so Claude can read them back.

    python3 tools/screen-tour/artifact.py

Publish it as index.html, with screens/, design/ and kit/ beside it.
"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "docs/screen-tour/index.html"

CSS = r"""
<meta name="claude:search" content="An interactive design review of the Purrperty iOS app: every screen, design board, shared component and user flow, with findings. Reviewers click Suggest on any screenshot, place a pin on it and write a change request; all suggestions collect in a side panel to filter, resolve or jump to. Styled like a manga page with ink-edged cards.">
<style>
.sg-btn{font:600 12.5px/1 -apple-system,system-ui,sans-serif;display:inline-flex;align-items:center;gap:6px;min-height:32px;padding:0 12px;margin-top:8px;border:2px solid var(--ink);border-radius:999px;background:#fff;color:var(--ink);cursor:pointer;box-shadow:2px 2px 0 var(--ink)}
.sg-btn:hover{background:var(--gold)} .sg-btn:focus-visible,.sg-x:focus-visible,#sg-fab:focus-visible{outline:3px solid var(--red);outline-offset:2px}
.sg-btn .n{background:var(--red);color:#fff;border-radius:999px;padding:2px 7px;font-size:11px}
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
 const doc={target:cur.key,label:cur.label,section:cur.section,kind,text,status:"open",x:pin?pin.x:null,y:pin?pin.y:null,image:cur.img?cur.img.getAttribute("src"):null,createdAt:new Date().toISOString()};
 try{await db.collection("suggestions").add(doc);dlg.close();state("Saved. Claude can read it from here.",3000)}catch(err){state("Couldn't save ("+(err&&err.code||"error")+"). Try again.")}finally{btn.disabled=false;btn.textContent="Save suggestion"}};

function li(s,n,full){const when=s.createdAt?new Date(s.createdAt).toLocaleString([], {month:"short",day:"numeric",hour:"numeric",minute:"2-digit"}):"";
 return `<li class="${s.status==="done"?"done":""}" data-id="${esc(s.id)}">${full?`<button class="sg-where" data-go="${esc(s.target)}">${esc(s.label)}</button><br>`:""}<span class="sg-kind k-${esc(s.kind)}">${esc(KINDS[s.kind]||s.kind)}</span>${s.x!=null?`<span class="sg-meta">pin ${n} · </span>`:""}<span class="sg-meta">${esc(when)}</span><p>${esc(s.text)}</p>${s.reply?`<p class="sg-meta">Claude: ${esc(s.reply)}</p>`:""}
 ${db?`<div class="sg-row"><button data-act="toggle">${s.status==="done"?"Reopen":"Mark done"}</button><button data-act="del">Delete</button></div>`:""}</li>`}
function render(){const by={};items.forEach(s=>(by[s.target]=by[s.target]||[]).push(s));
 targets.forEach(t=>{const mine=by[t.key]||[];const open=mine.filter(s=>s.status!=="done").length;const n=t.btn.querySelector(".n");n.hidden=!mine.length;n.textContent=open||"✓";
  t.ul.innerHTML=mine.map((s,i)=>li(s,i+1,false)).join("");
  if(t.img){const h=t.img.parentElement;h.querySelectorAll(":scope > .sg-pin").forEach(p=>p.remove());mine.forEach((s,i)=>{if(s.x==null)return;const p=document.createElement("span");p.className="sg-pin"+(s.status==="done"?" done":"");p.style.left=(t.img.offsetLeft+t.img.offsetWidth*s.x/100)+"px";p.style.top=(t.img.offsetTop+t.img.offsetHeight*s.y/100)+"px";p.textContent=i+1;h.append(p)})}});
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

def main():
    html = SRC.read_text()
    html = html.replace("<title>Purrperty super document</title>",
                        "<title>Purrperty super document</title>" + CSS, 1)
    # The lightbox click handler must not swallow pin clicks inside the dialog.
    html = html.replace('document.querySelectorAll("main img, .wrap img")',
                        'document.querySelectorAll(".wrap img:not(#sg-dlg img)")', 1)
    html = html.replace("</body></html>", BODY + "</body></html>", 1)
    out = SRC.with_name("review.html")
    out.write_text(html)
    print("wrote", out, len(html), "bytes")

if __name__ == "__main__":
    main()
