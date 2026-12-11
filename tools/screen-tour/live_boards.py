#!/usr/bin/env python3
"""Animated versions of the design-language boards for the review artifact.

Reads the boards' HTML (from the "Purrperty Manga Redesign" canvas) in
docs/screen-tour/live/src/ and writes docs/screen-tour/live/<Board>.html
with motion added: each effect plays, holds, and rests, on a loop, so the
board shows what the app does. The script tags the elements at runtime, so
the canvas markup stays as it was drawn.

The pages fit their width, pause when scrolled away or when the parent
page adds the "paused" class, and stand still under Reduce Motion.

    python3 tools/screen-tour/live_boards.py
"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
LIVE = ROOT / "docs/screen-tour/live"

# Shared by every board: fitting, pausing, a pop for sound-effect lettering.
COMMON_CSS = r"""
html,body{margin:0;overflow:hidden;background:#fff}
body>*:first-child{transform-origin:0 0}
.paused *,.paused *::before,.paused *::after{animation-play-state:paused!important}
@media (prefers-reduced-motion:reduce){*,*::before,*::after{animation:none!important;transition:none!important}}
@keyframes pop{0%,8%{transform:scale(0) rotate(var(--r,0deg));opacity:0}16%{transform:scale(1.35) rotate(var(--r,0deg));opacity:1}24%,82%{transform:scale(1) rotate(var(--r,0deg));opacity:1}95%,100%{transform:scale(1) rotate(var(--r,0deg));opacity:0}}
.pop{animation:pop var(--d,3.6s) var(--delay,0s) infinite both}
"""

COMMON_JS = r"""
const root=document.body.firstElementChild, W=root.offsetWidth, H=root.offsetHeight;
function fit(){const s=innerWidth/W;root.style.transform=`scale(${s})`;document.body.style.height=H*s+"px"}
addEventListener("resize",fit);fit();
new IntersectionObserver(es=>document.documentElement.classList.toggle("offscreen",!es[0].isIntersecting)).observe(root);
const css=document.createElement("style");css.textContent=".offscreen *{animation-play-state:paused!important}";document.head.append(css);
// keep each element's own drawn rotation inside the keyframes
function keepRotate(el){const m=(el.getAttribute("style")||"").match(/rotate\((-?[\d.]+)deg\)/);if(m){el.style.setProperty("--r",m[1]+"deg");el.style.transform=""}}
function tag(el,cls,vars){if(!el)return;keepRotate(el);if(cls)el.classList.add(...cls.split(" "));for(const k in vars||{})el.style.setProperty(k,vars[k])}
function count(el,from,to,ms,every){if(!el)return;const fmt=n=>"$"+Math.round(n).toLocaleString("en-US");
 const run=()=>{if(document.documentElement.classList.contains("paused")||document.documentElement.classList.contains("offscreen")||matchMedia("(prefers-reduced-motion: reduce)").matches){el.textContent=fmt(to);return}
  const t0=performance.now();const step=t=>{const k=Math.min(1,(t-t0)/ms);el.textContent=fmt(from+(to-from)*(1-Math.pow(1-k,3)));if(k<1)requestAnimationFrame(step)};requestAnimationFrame(step)};
 run();setInterval(run,every)}
"""

BOARDS = {}

# ------------------------------------------------------------- Effects
BOARDS["Effects"] = (r"""
.fr{will-change:auto}
/* 1 panel cut */
@keyframes wipe{0%,10%{transform:translateX(75%);opacity:0}14%{opacity:1}32%,84%{transform:none;opacity:1}96%,100%{transform:none;opacity:0}}
@keyframes speed{0%,24%{opacity:0;transform:translateX(30px)}32%{opacity:.6;transform:none}50%,100%{opacity:0}}
.t0 .mv{animation:wipe 3.6s var(--delay) infinite both}.t0 .speed{animation:speed 3.6s var(--delay) infinite both}
/* 2 close-up */
@keyframes zoomin{0%,10%{transform:scale(.55)}34%,84%{transform:scale(1.15)}96%,100%{transform:scale(1.15);opacity:0}}
@keyframes focusin{0%,12%{opacity:0;transform:scale(1.4) rotate(0deg)}34%,84%{opacity:.7;transform:scale(1) rotate(6deg)}96%,100%{opacity:0}}
.t1 .card{animation:zoomin 3.6s var(--delay) infinite both}.t1 .focus{animation:focusin 3.6s var(--delay) infinite both}
/* 3 claw slash */
@keyframes slash{0%,14%{clip-path:inset(0 0 0 100%)}30%,84%{clip-path:inset(0)}96%,100%{clip-path:inset(0);opacity:0}}
@keyframes archive{0%,26%{transform:none;opacity:1}46%,84%{transform:translateX(-24px) rotate(-2deg);opacity:.55}96%,100%{opacity:0}}
.t2 svg{animation:slash 3.6s var(--delay) infinite both}.t2 .card{animation:archive 3.6s var(--delay) infinite both}
/* 4 paper tear */
@keyframes tearL{0%,18%{transform:none}38%,84%{transform:rotate(-6deg) translateX(-8px)}96%,100%{transform:rotate(-6deg) translateX(-8px);opacity:0}}
@keyframes tearR{0%,18%{transform:none}38%,84%{transform:rotate(7deg) translate(14px,6px)}96%,100%{transform:rotate(7deg) translate(14px,6px);opacity:0}}
.t3 .half-l{animation:tearL 3.6s var(--delay) infinite both}.t3 .half-r{animation:tearR 3.6s var(--delay) infinite both}
/* 5 charge up */
@keyframes charge{0%,8%{stroke-dasharray:0 214}55%{stroke-dasharray:214 0}84%{stroke-dasharray:214 0;opacity:1}96%,100%{stroke-dasharray:214 0;opacity:0}}
@keyframes burst{0%,54%{opacity:0;transform:scale(.6)}62%{opacity:1;transform:scale(1.15)}84%{opacity:1;transform:scale(1)}96%,100%{opacity:0}}
@keyframes core{0%,54%{transform:scale(1)}60%{transform:scale(1.5)}70%,100%{transform:scale(1)}}
.t4 .ring{animation:charge 3.6s var(--delay) infinite both}.t4 .rays{transform-origin:100px 70px;animation:burst 3.6s var(--delay) infinite both}.t4 .core{transform-origin:100px 70px;animation:core 3.6s var(--delay) infinite both}
/* 6 purr pulls */
@keyframes pull{0%,10%{transform:none}40%{transform:translateY(34px)}48%{transform:translateY(-8px)}56%,100%{transform:none}}
.t5 img,.t5 .card{animation:pull 3.6s var(--delay) infinite both}.t5 .sfx{--d:3.6s;animation:pop 3.6s calc(var(--delay) + 1.5s) infinite both}
/* 7 power counter */
@keyframes star{0%,8%{transform:scale(.3) rotate(-40deg);opacity:0}30%{transform:scale(1.15) rotate(8deg);opacity:1}40%,84%{transform:scale(1) rotate(0);opacity:1}96%,100%{opacity:0}}
.t6 svg{animation:star 3.6s var(--delay) infinite both}
/* 8 one shake */
@keyframes shake{0%,12%{transform:rotate(-2deg) translateY(-60px);opacity:0}22%{transform:rotate(-2deg);opacity:1}26%{transform:rotate(-2deg) translateX(-10px)}30%{transform:rotate(-2deg) translateX(9px)}34%{transform:rotate(-2deg) translateX(-6px)}38%{transform:rotate(-2deg) translateX(4px)}42%,84%{transform:rotate(-2deg)}96%,100%{transform:rotate(-2deg);opacity:0}}
@keyframes waves{0%,22%{opacity:0}28%,44%{opacity:1}56%,100%{opacity:0}}
.t7 .card{animation:shake 3.6s var(--delay) infinite both}.t7 svg{animation:waves 3.6s var(--delay) infinite both}
/* 9 found it */
@keyframes land{0%,10%{transform:translateY(-70px);opacity:0}26%{transform:translateY(6px);opacity:1}32%,84%{transform:none;opacity:1}96%,100%{opacity:0}}
@keyframes twinkle{0%,24%{transform:scale(0) rotate(0);opacity:0}34%{transform:scale(1.4) rotate(90deg);opacity:1}46%,84%{transform:scale(1) rotate(180deg);opacity:1}96%,100%{opacity:0}}
.t8 .card{animation:land 3.6s var(--delay) infinite both}.t8 .spark{animation:twinkle 3.6s var(--delay) infinite both}
/* 10 dizzy purr */
@keyframes dizzy{0%,100%{transform:rotate(0)}15%{transform:rotate(-9deg)}30%{transform:rotate(8deg)}45%{transform:rotate(-5deg)}60%{transform:rotate(0)}}
@keyframes cloud{0%,100%{transform:translate(0,0) rotate(0)}25%{transform:translate(4px,-2px) rotate(8deg)}50%{transform:translate(-3px,1px) rotate(-6deg)}75%{transform:translate(2px,2px) rotate(4deg)}}
@keyframes retry{0%,55%{transform:none}62%{transform:translate(2px,3px);box-shadow:0 0 0 #2B1712}70%,100%{transform:none}}
.t9 img{transform-origin:50% 90%;animation:dizzy 3.6s var(--delay) infinite both}.t9 .cloud{animation:cloud 1.2s infinite linear}.t9 .retry{animation:retry 3.6s var(--delay) infinite both}
/* 11 silent panel */
@keyframes dot{0%,100%{opacity:.15}20%,60%{opacity:1}}
.t10 .dot{display:inline-block;animation:dot 2.4s infinite both}.t10 .dot:nth-child(2){animation-delay:.3s}.t10 .dot:nth-child(3){animation-delay:.6s}
/* 12 paw seal */
@keyframes stamp{0%,10%{transform:rotate(-14deg) scale(3);opacity:0}22%{transform:rotate(-14deg) scale(.9);opacity:1}28%,84%{transform:rotate(-14deg) scale(1);opacity:1}96%,100%{opacity:0}}
@keyframes splash{0%,20%{transform:scale(0);opacity:0}30%{transform:scale(1.2);opacity:.9}40%,84%{transform:scale(1);opacity:.9}96%,100%{opacity:0}}
.t11 .seal{animation:stamp 3.6s var(--delay) infinite both}.t11 .ink{transform-origin:100px 70px;animation:splash 3.6s var(--delay) infinite both}
""", r"""
const tiles=[...root.querySelectorAll(":scope > div:nth-child(2) > div")];
tiles.forEach((t,i)=>{t.classList.add("t"+i);t.style.setProperty("--delay",(i*0.22)+"s")});
const fr=i=>tiles[i]&&tiles[i].querySelector(".fr");
// 1 panel cut: everything on the Repairs side slides in
[...fr(0).children].forEach((c,j)=>{if(j>=1&&!c.classList.contains("speed")&&!(c.tagName==="SPAN"&&/Home/.test(c.textContent)))c.classList.add("mv")});
// 4 paper tear
const halves=fr(3).querySelectorAll(".card");halves[0].classList.add("half-l");halves[1].classList.add("half-r");halves.forEach(h=>h.style.transform="");
// 5 charge up
const cs=fr(4).querySelectorAll("circle");cs[1].classList.add("ring");cs[2].classList.add("core");fr(4).querySelector("g").classList.add("rays");
// 9 found it
fr(8).querySelector(":scope > svg").classList.add("spark");
// 10 dizzy purr
fr(9).querySelector("svg").classList.add("cloud");
[...fr(9).querySelectorAll("span")].forEach(s=>{if(s.textContent.trim()==="Try again")s.classList.add("retry")});
// 11 silent panel: three dots that breathe
const ell=[...fr(10).querySelectorAll("span")].find(s=>s.textContent.trim()==="…");if(ell)ell.innerHTML='<span class="dot">•</span><span class="dot">•</span><span class="dot">•</span>';
// 12 paw seal
fr(11).querySelector(":scope > div").classList.add("seal");fr(11).querySelector("g").classList.add("ink");
// sound-effect lettering pops after its action
const sfxDelay={3:.75,6:.9,7:.75,8:.9};
tiles.forEach((t,i)=>t.querySelectorAll(".sfx").forEach(s=>{if(i===5)return;tag(s,"pop",{"--delay":`calc(${i*0.22}s + ${sfxDelay[i]||.6}s)`})}));
keepRotate(fr(5).querySelector(".sfx"));
// 7 power counter
const big=[...fr(6).querySelectorAll("span")].find(s=>/\$96,050/.test(s.textContent)&&s.style.fontSize);count(big,95200,96050,1100,3600);
""")

# --------------------------------------------------------------- Marks
BOARDS["Marks"] = (r"""
@keyframes breathe{0%,100%{transform:scale(1,1)}50%{transform:scale(1.015,.985)}}
.stage img{transform-origin:50% 100%;animation:breathe 3.2s ease-in-out infinite}
.stage>:not(img){transform-origin:50% 50%}
@keyframes drip{0%{transform:translateY(-6px);opacity:0}15%{opacity:1}70%{transform:translateY(10px);opacity:1}100%{transform:translateY(18px);opacity:0}}
@keyframes throb{0%,100%{transform:scale(1)}12%{transform:scale(1.35)}24%{transform:scale(.95)}36%{transform:scale(1.25)}50%{transform:scale(1)}}
@keyframes twinkle{0%,100%{transform:scale(1) rotate(0)}25%{transform:scale(.6) rotate(25deg)}50%{transform:scale(1.2) rotate(0)}}
@keyframes jump{0%,40%,100%{transform:translateY(0) rotate(var(--r))}10%{transform:translateY(-14px) rotate(var(--r)) scale(1.15)}20%{transform:translateY(0) rotate(var(--r))}28%{transform:translateY(-5px) rotate(var(--r))}}
@keyframes zz{0%{transform:translate(-10px,16px) rotate(var(--r)) scale(.6);opacity:0}25%{opacity:1}100%{transform:translate(8px,-16px) rotate(var(--r)) scale(1.1);opacity:0}}
@keyframes tilt{0%,100%{transform:rotate(var(--r))}25%{transform:rotate(calc(var(--r) - 20deg))}50%{transform:rotate(calc(var(--r) + 10deg))}}
@keyframes jitter{0%,100%{transform:translate(0,0) rotate(0)}25%{transform:translate(3px,-2px) rotate(6deg)}50%{transform:translate(-3px,1px) rotate(-5deg)}75%{transform:translate(2px,2px) rotate(3deg)}}
.m0{animation:drip 1.8s ease-in infinite}.m1{animation:throb 1.6s infinite}
.m2 path:nth-child(1){transform-origin:16px 16px;animation:twinkle 1.8s infinite}.m2 path:nth-child(2){transform-origin:33px 32px;animation:twinkle 1.8s .6s infinite}
.m3{animation:jump 2s infinite}.m4{animation:zz 2.6s ease-out infinite}.m5{animation:tilt 2.4s ease-in-out infinite}.m6{animation:jitter 1.1s linear infinite}
/* bubbles */
@keyframes say{0%,8%{transform:scale(0);opacity:0}18%{transform:scale(1.08);opacity:1}24%,86%{transform:scale(1);opacity:1}96%,100%{opacity:0}}
@keyframes shout{0%,8%{transform:scale(0) rotate(-6deg);opacity:0}16%{transform:scale(1.15) rotate(3deg);opacity:1}20%{transform:scale(1) rotate(-2deg)}24%{transform:rotate(2deg)}28%,86%{transform:none;opacity:1}96%,100%{opacity:0}}
@keyframes puff{0%,6%{transform:scale(0);opacity:0}14%,86%{transform:scale(1);opacity:1}96%,100%{opacity:0}}
@keyframes slidein{0%,8%{transform:translateX(-40px);opacity:0}20%,86%{transform:none;opacity:1}96%,100%{opacity:0}}
.b-say{transform-origin:50% 120%;animation:say 4.4s infinite both}
.b-shout{animation:shout 4.4s .3s infinite both}
.b-dot1{animation:puff 4.4s .6s infinite both}.b-dot2{animation:puff 4.4s .75s infinite both}.b-think{transform-origin:0 100%;animation:say 4.4s .9s infinite both}
.b-nar{animation:slidein 4.4s 1.2s infinite both}
""", r"""
const marks=[...root.querySelectorAll(".stage")].map(s=>s.querySelector(":scope > :not(img)"));
marks.forEach((m,i)=>{tag(m,"m"+i)});
document.querySelectorAll(".stage img").forEach((im,i)=>im.style.animationDelay=(-i*0.45)+"s");
tag(root.querySelector(".bub"),"b-say");
const spiky=[...root.querySelectorAll("svg polygon")].map(p=>p.closest("div"))[0];tag(spiky,"b-shout");
const dots=root.querySelectorAll(".dot");tag(dots[0],"b-dot1");tag(dots[1],"b-dot2");tag(root.querySelector(".think"),"b-think");
tag(root.querySelector(".nar"),"b-nar");
""")

# ---------------------------------------------------------------- Main
BOARDS["Main"] = (r"""
@keyframes bob{0%,100%{transform:translateY(0)}50%{transform:translateY(-8px)}}
@keyframes spin{to{transform:rotate(360deg)}}
.purr{animation:bob 2.8s ease-in-out infinite}.rays{animation:spin 24s linear infinite}
@keyframes rise{0%{transform:translateY(16px);opacity:0}100%{transform:none;opacity:1}}
.rule{opacity:0;animation:rise .5s var(--delay) both}
/* materials: panel turns hot, button presses, chips and bubble pop */
@keyframes hot{0%,30%{box-shadow:4px 5px 0 #FFB3A6}40%,80%{box-shadow:4px 5px 0 #CC2E2E}90%,100%{box-shadow:4px 5px 0 #FFB3A6}}
@keyframes press{0%,40%,56%,100%{transform:none;box-shadow:3px 4px 0 #2B1712}46%,50%{transform:translate(3px,4px);box-shadow:0 0 0 #2B1712}}
.hotp{animation:hot 4.8s infinite}.press{animation:press 4.8s infinite}
.chip.pop,.bub.pop{--d:4.8s}
/* colours: swatches pop in turn */
@keyframes sw{0%,6%{transform:scale(0)}12%{transform:scale(1.25)}18%,100%{transform:scale(1)}}
.sw{animation:sw 4.8s var(--delay) infinite both}
/* goes away: a strike draws through, then the chip fades */
@keyframes strike{0%,20%{background-size:0 3px}40%,100%{background-size:100% 3px}}
@keyframes fade{0%,40%{opacity:1}60%,90%{opacity:.35}100%{opacity:1}}
.gone{background-image:linear-gradient(#CC2E2E,#CC2E2E);background-repeat:no-repeat;background-position:0 55%;animation:strike 4.8s var(--delay) infinite both,fade 4.8s var(--delay) infinite both}
""", r"""
const hero=root.firstElementChild.children[1];
tag(hero.querySelector(".lines"),"rays");tag(hero.querySelector("img"),"purr");
const panels=[...root.children[1].children];
panels[0].querySelectorAll(".p").forEach((p,i)=>tag(p,"rule",{"--delay":(0.3+i*0.35)+"s"}));
new IntersectionObserver((es,o)=>{if(es[0].isIntersecting){panels[0].querySelectorAll(".rule").forEach(r=>{r.style.animationName="none";r.offsetWidth;r.style.animationName=""});}}).observe(panels[0]);
tag(panels[1].querySelector(".pn"),"hotp");tag(panels[1].querySelector(".btn"),"press");
panels[1].querySelectorAll(".chip").forEach((c,i)=>tag(c,"pop",{"--delay":(1.2+i*0.25)+"s"}));
tag(panels[1].querySelector(".bub"),"pop",{"--delay":"1.9s"});panels[1].querySelector(".bub").style.transformOrigin="50% 130%";
panels[2].querySelectorAll("span[style*='36px']").forEach((s,i)=>tag(s,"sw",{"--delay":(i*0.18)+"s"}));
const big=[...panels[3].querySelectorAll("span")].find(s=>/\$96,050/.test(s.textContent));count(big,0,96050,1400,4800);
panels[4].querySelectorAll(".sfx").forEach((s,i)=>{s.style.setProperty("--r","-8deg");tag(s,"pop",{"--delay":(i*0.5)+"s","--d":"4.8s"})});
root.lastElementChild.querySelectorAll(".chip").forEach((c,i)=>tag(c,"gone",{"--delay":(i*0.3)+"s"}));
""")

# ------------------------------------------------------- screen boards
# The phone-screen boards share one engine: every cycle the screen "loads"
# the way the app does (panels rise in reading order, bubbles and lettering
# pop, hero numbers count up, bars fill, the board's own drawn animations
# replay), then it holds. Purr bobs and focus lines turn the whole time.
SCREEN_CSS = r"""
@keyframes gin{from{opacity:0;transform:translateY(22px)}}
@keyframes gfade{from{opacity:0}}
@keyframes gpop{0%{opacity:0;transform:scale(.2) rotate(var(--r,0deg))}60%{opacity:1;transform:scale(1.12) rotate(var(--r,0deg))}100%{transform:scale(1) rotate(var(--r,0deg))}}
@keyframes gbar{from{transform:scaleX(0)}}
@keyframes gbob{0%,100%{translate:0 0}50%{translate:0 -7px}}
@keyframes gspin{to{rotate:360deg}}
.g-in{animation:gin .55s cubic-bezier(.2,.9,.3,1.15) var(--dl,0s) both}
.g-fade{animation:gfade .5s var(--dl,0s) both}
.g-pop{animation:gpop .5s cubic-bezier(.3,1.6,.5,1) var(--dl,0s) both}
.g-bar{transform-origin:0 50%;animation:gbar .9s cubic-bezier(.2,.8,.3,1) var(--dl,0s) both}
.g-purr{animation:gbob 3s ease-in-out infinite}
.g-rays{animation:gspin 40s linear infinite}
"""

SCREEN_JS = r"""
const CYCLE=(window.BOARD&&BOARD.cycle)||9000, GAP=(window.BOARD&&BOARD.gap)||1.5;
const H0=root.offsetHeight, tagged=new Set();
const top=el=>{let y=0,n=el;while(n&&n!==root){y+=n.offsetTop;n=n.offsetParent}return y};
const delayAt=el=>Math.min(3.2,0.15+top(el)/H0*GAP*(H0/844));
const own=el=>getComputedStyle(el).animationName!=="none";
function motionClass(el,kind){const st=el.getAttribute("style")||"";const tr=(st.match(/transform:\s*([^;]+)/)||[])[1]||"";
 if(tr&&!/^rotate\([^)]*\)\s*$/.test(tr.trim()))return "g-fade";keepRotate(el);return kind}
function mark(el,kind,dl){if(!el||tagged.has(el)||own(el))return;for(const t of tagged)if(t.contains(el)&&kind==="g-in")return;
 tagged.add(el);el.classList.add(motionClass(el,kind));el.style.setProperty("--dl",(dl??delayAt(el)).toFixed(2)+"s")}
// Purr and focus lines
root.querySelectorAll("img").forEach((im,i)=>{im.classList.add("g-purr");im.style.animationDelay=(-i*0.7)+"s"});
root.querySelectorAll(".lines,.burst").forEach(l=>l.classList.add("g-rays"));
// panels in reading order
const panels=[...root.querySelectorAll("*")].filter(el=>{if(el.closest("svg"))return false;const c=getComputedStyle(el);
 return parseFloat(c.borderTopWidth)>=2&&el.offsetHeight>34&&el.offsetHeight<H0*0.42&&el.offsetWidth>60&&!el.querySelector(".tbi,.tb")});
panels.forEach(el=>mark(el,"g-in"));
(window.BOARD&&BOARD.extraIn||[]).forEach(sel=>root.querySelectorAll(sel).forEach(el=>mark(el,"g-in")));
// talk and lettering pop a beat after their panel
root.querySelectorAll(".bub,.say,.think,.nar,.them,.me,.sfx,.word,.dot").forEach(el=>{tagged.delete(el);el.classList.remove("g-in","g-fade");mark(el,"g-pop",delayAt(el)+0.35)});
[...root.querySelectorAll("svg polygon")].forEach(pg=>{const d=pg.closest("div");if(d&&d!==root){tagged.delete(d);d.classList.remove("g-in","g-fade");mark(d,"g-pop",delayAt(d)+0.3)}});
root.querySelectorAll(".chip").forEach(el=>mark(el,"g-pop",delayAt(el)+0.45));
// bars fill: thin coloured fills drawn with a % width
[...root.querySelectorAll("[style*='width:'][style*='%']")].forEach(el=>{const c=getComputedStyle(el);
 if(el.offsetHeight>0&&el.offsetHeight<=18&&!/rgba\(0, 0, 0, 0\)|rgb\(255, 255, 255\)/.test(c.backgroundColor)&&!el.classList.contains("ln"))mark(el,"g-bar",delayAt(el)+0.4)});
// hero numbers count up
const nums=[...root.querySelectorAll("span,div,b,strong")].filter(el=>el.children.length===0&&parseFloat(getComputedStyle(el).fontSize)>=24&&/^(CA)?\$?\d[\d,]*%?$/.test(el.textContent.trim()));
const counters=nums.map(el=>{const t=el.textContent.trim(),pre=(t.match(/^(CA)?\$?/)||[""])[0],pct=t.endsWith("%"),to=+t.replace(/[^\d]/g,"");return{el,pre,pct,to,d:delayAt(el)+0.3}});
function runCounts(){counters.forEach(c=>{const fmt=n=>c.pre+Math.round(n).toLocaleString("en-US")+(c.pct?"%":"");c.el.textContent=fmt(0);
 setTimeout(()=>{const t0=performance.now();const step=t=>{const k=Math.min(1,(t-t0)/1100);c.el.textContent=fmt(c.to*(1-Math.pow(1-k,3)));if(k<1)requestAnimationFrame(step)};requestAnimationFrame(step)},c.d*1000)})}
const still=()=>document.documentElement.classList.contains("paused")||document.documentElement.classList.contains("offscreen")||matchMedia("(prefers-reduced-motion: reduce)").matches;
function replay(){if(still())return;document.getAnimations().forEach(a=>{const it=a.effect&&a.effect.getTiming().iterations;if(it!==Infinity){a.currentTime=0;a.play()}});runCounts();window.BOARD&&BOARD.onCycle&&BOARD.onCycle()}
if(!matchMedia("(prefers-reduced-motion: reduce)").matches)runCounts();
setInterval(replay,CYCLE);
"""

SCREENS = {
  "Home": ("", ""), "Maintenance": ("", ""), "Messages": ("", ""), "Search": ("", ""),
  "PropertyDetail": ("", ""), "RepairDetail": ("", "window.BOARD={gap:2.2,cycle:10000};"),
  "Properties": ("", "window.BOARD={gap:1.8,cycle:10000};"),
  "Loading": ("", "window.BOARD={cycle:6400};"),
  "Chat": ("", "window.BOARD={gap:3,cycle:10000};"),
  "PaidInFull": (r"""
@keyframes slam{0%{opacity:0;transform:scale(2.6)}55%{opacity:1;transform:scale(.92)}100%{transform:scale(1)}}
.word{animation:slam .5s cubic-bezier(.3,1.5,.5,1) var(--dl) both!important}
""", "window.BOARD={cycle:8000};"),
  "TabBar": (r"""
.hl{position:absolute;top:50px;width:48px;height:48px;margin-left:-24px;border-radius:999px;background:#CC2E2E;border:2.5px solid #2B1712;box-sizing:border-box;box-shadow:2px 3px 0 #2B1712;z-index:1;transition:left .45s cubic-bezier(.3,1.4,.5,1),opacity .2s,transform .45s}
.hl.moving{transform:scaleX(1.35)}
nav a{z-index:2}nav a span{transition:opacity .2s}nav a.on span{opacity:0}nav a.on svg{translate:0 7px;transition:translate .3s}nav a svg{transition:stroke .2s}
@keyframes toe{0%,100%{translate:0 0}40%{translate:0 -6px}}
.pawon .toes{animation:toe .5s cubic-bezier(.3,1.6,.5,1) both}
""", r"""
window.BOARD={skipEngine:true};
const nav=root, links=[...nav.querySelectorAll("a")], svg=nav.querySelector("svg"), toes=svg.querySelector("g[fill]"), pads=[...svg.querySelectorAll(":scope > path")].slice(-1), padIcon=svg.querySelector("g[transform]");
toes.classList.add("toes");
const hl=document.createElement("div");hl.className="hl";nav.prepend(hl);
const stops=[links[0],links[1],"paw",links[2],links[3]];let i=0;
function setPaw(on){toes.setAttribute("fill",on?"#CC2E2E":"#FFB3A6");pads[0].setAttribute("fill",on?"#CC2E2E":"#FFB3A6");padIcon.setAttribute("stroke",on?"#FFFFFF":"#2B1712");nav.classList.toggle("pawon",on);if(on){toes.style.animation="none";toes.getBoundingClientRect();toes.style.animation=""}}
function go(){const s=stops[i%stops.length];links.forEach(a=>{a.querySelector("svg").setAttribute("stroke","#2B1712");a.classList.remove("on")});
 if(s==="paw"){hl.style.opacity=0;setPaw(true)}else{setPaw(false);const x=s.offsetLeft+30;hl.classList.add("moving");hl.style.opacity=1;hl.style.left=x+"px";setTimeout(()=>hl.classList.remove("moving"),220);s.querySelector("svg").setAttribute("stroke","#FFFFFF");s.classList.add("on")}i++}
go();setInterval(()=>{if(!document.documentElement.classList.contains("paused")&&!document.documentElement.classList.contains("offscreen")&&!matchMedia("(prefers-reduced-motion: reduce)").matches)go()},1300);
"""),
}
for name,(css,js) in SCREENS.items():
    if name == "TabBar":
        BOARDS[name] = (css, js)
    else:
        BOARDS[name] = (SCREEN_CSS + css, js + SCREEN_JS)


def main():
    for name, (css, js) in BOARDS.items():
        src = (LIVE / "src" / f"{name}.html").read_text()
        css_block = f"<style>{COMMON_CSS}{css}</style>"
        js_block = f"<script>{{{COMMON_JS}{js}}}</script>"
        out = src.replace("</head>", css_block + "</head>", 1).replace("</body>", js_block + "</body>", 1)
        (LIVE / f"{name}.html").write_text(out)
        print("wrote", LIVE / f"{name}.html")

if __name__ == "__main__":
    main()
