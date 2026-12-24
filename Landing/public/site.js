"use strict";

const $ = selector => document.querySelector(selector);
const all = selector => [...document.querySelectorAll(selector)];
const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const fine = matchMedia("(hover: hover) and (pointer: fine)");
const art = $(".art");
const tape = $(".deck");

function openInstall() {
  $("#install").open = true;
}
if (location.hash === "#install") openInstall();
window.addEventListener("hashchange", () => { if (location.hash === "#install") openInstall(); });
for (const link of all('a[href="#install"]')) link.addEventListener("click", openInstall);

// Keep the same waveform on the cover and inside the transcript.
function waveform(svg, count) {
  const width = 840 / count;
  const bars = Array.from({length: count}, (_, i) => {
    const t = i / count;
    const loudness = Math.abs(Math.sin(t * 27.1) * Math.cos(t * 17.8));
    const grain = .43 + .57 * Math.abs(Math.sin(i * 19.164));
    const h = 3 + grain * loudness * 41;
    const bar = document.createElementNS("http://www.w3.org/2000/svg", "rect");
    const w = width * .44;
    for (const [k,v] of Object.entries({x:i*width, y:(44-h)/2, width:w, height:h, rx:w/2})) {
      bar.setAttribute(k, v.toFixed(2));
    }
    return bar;
  });
  svg.append(...bars);
  return bars;
}
const wave = waveform($(".timeline"), 100);
// Change speed without jumping to a different phase of the spin.
function setReelSpeed(speed) {
  for (const reel of all(".reel")) {
    for (const animation of reel.getAnimations?.() || []) animation.updatePlaybackRate?.(speed);
  }
}
tape.addEventListener("pointerenter", () => {
  if (fine.matches && !reduced.matches) setReelSpeed(3);
});
tape.addEventListener("pointerleave", () => setReelSpeed(1));
art.addEventListener("pointermove", e => {
  if (reduced.matches || !fine.matches) return;
  const r = art.getBoundingClientRect();
  const x = (e.clientX-r.left)/r.width - .5;
  const y = (e.clientY-r.top)/r.height - .5;
  tape.style.setProperty("--rx", -17*y + "deg");
  tape.style.setProperty("--ry", 21*x + "deg");
});
art.addEventListener("pointerleave", () => {
  tape.style.removeProperty("--rx");
  tape.style.removeProperty("--ry");
});

let drawing = false;
function parallax() {
  drawing = false;
  if (reduced.matches || scrollY > innerHeight * 1.65) return;
  const travel = Math.min(1, scrollY / innerHeight);
  tape.style.setProperty("--scroll", -11*travel+"deg");
  tape.style.setProperty("--shift", 11*travel+"%");
}
window.addEventListener("scroll", () => {
  if (!drawing) { drawing = true; requestAnimationFrame(parallax); }
}, {passive:true});
parallax();

const tabs = all('[role="tab"]');
const lines = all(".lines li");
const moments = lines.map(line => Number(line.querySelector("time").textContent.slice(3)));
const player = $("#player");
const seek = $(".seek input");
const rate = $("#rate input");
const duration = Number(seek.max);
const questions = all(".questions button");
const next = $(".next");
const answers = [
  ["В четверг команда только получит фотографии. Марине нужен вечер на каталог, поэтому запуск перенесли на пятницу, на 10:00.",1],
  ["Илья сам опубликует сайт в пятницу в 10:00.",2],
  ["Марина обновит каталог с новыми фотографиями к вечеру четверга.",1]
];
let active = 0, seconds = 0, playing = false, started = 0, ticker = 0, lastMark = -1;
function clock(time) { return "00:" + String(Math.floor(time)).padStart(2, "0"); }
function position(time) {
  seconds = Math.max(0, Math.min(time,duration));
  const index = moments.findLastIndex(t => t <= seconds);
  lines.forEach((row,i) => row.classList.toggle("active",i===index));
  seek.value = seconds;
  const stamp = clock(seconds);
  if ($("#stamp").textContent !== stamp) {
    $("#stamp").textContent = stamp;
    seek.setAttribute("aria-valuetext",stamp + " из 00:18");
  }
  const mark = Math.round(seconds / duration * wave.length);
  if (mark !== lastMark) {
    wave.forEach((bar,i) => bar.classList.toggle("past",i < mark));
    lastMark = mark;
  }
}
function pause() {
  playing = false;
  clearInterval(ticker);
  player.setAttribute("aria-label",seconds >= duration ? "Показать реплики сначала" : "Начать показ реплик");
  player.querySelector("use").setAttribute("href","#play");
}
function selectTab(index,focus=false) {
  pause();
  active = index;
  tabs.forEach((tab,i) => {
    tab.setAttribute("aria-selected",String(i === index));
    tab.tabIndex = i === index ? 0 : -1;
    document.getElementById(tab.getAttribute("aria-controls")).hidden = i !== index;
  });
  next.firstChild.nodeValue = ["Итоги ", "Спросить ", "К началу "][index];
  $(".scrub").hidden = index !== 0;
  if(focus) tabs[index].focus({preventScroll:true});
}
function play() {
  if (seconds >= duration) position(0);
  playing = true;
  started = performance.now() - seconds*1000/rate.value;
  player.setAttribute("aria-label","Пауза");
  player.querySelector("use").setAttribute("href","#pause");
  ticker = setInterval(() => {
    position((performance.now() - started)*rate.value/1000);
    if(seconds >= duration) pause();
  }, 80);
}
function answer(index) {
  const [sentence, source] = answers[index];
  $(".bubble").textContent = questions[index].textContent;
  $("#reply").textContent = sentence;
  $(".source").dataset.source = String(source);
  $(".source").textContent = "К реплике · " + clock(moments[source]) + " ↗";
  questions.forEach((q,i) => { q.hidden = i === index; });
}
tabs.forEach((tab,i) => {
  tab.addEventListener("click", () => selectTab(i));
  tab.addEventListener("keydown", e => {
    const moves = { ArrowRight:(i+1)%3, ArrowLeft:(i+2)%3, Home:0, End:2 };
    if (!Object.hasOwn(moves,e.key)) return;
    e.preventDefault();
    selectTab(moves[e.key],true);
  });
});
questions.forEach((q,i) => q.addEventListener("click", e => {
  answer(i);
  if (e.detail === 0) $(".source").focus({preventScroll:true});
}));
for (const button of all("[data-source]")) {
  button.addEventListener("click", () => {
    selectTab(0,true);
    position(moments[Number(button.dataset.source)]);
  });
}
player.addEventListener("click", () => playing ? pause() : play());
next.addEventListener("click", () => {
  if(active === 2) { position(0); answer(0); }
  selectTab((active+1)%3,true);
});
seek.addEventListener("input", () => { pause(); position(Number(seek.value)); });
document.addEventListener("visibilitychange", () => {if(document.hidden) pause();});
for (const link of all("[data-demo]")) {
  link.addEventListener("click", e => {
    if(e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    if (location.protocol !== "file:" && location.hash !== "#demo") history.pushState(null,"","#demo");
    selectTab(0,true);
    position(0);answer(0);
    const small = matchMedia("(max-width:820px)").matches || innerHeight < $(".app").offsetHeight + 130;
    $(small ? ".app" : "#demo").scrollIntoView({block:"center"});
    if (!reduced.matches) play();
  });
}
answer(0);position(0);

if ("IntersectionObserver" in window) {
  const appear = new IntersectionObserver(entries => {
    for(const entry of entries) if(entry.isIntersecting) {
      entry.target.classList.remove("pending");
      appear.unobserve(entry.target);
    }
  },{rootMargin:"0px 0px -2% 0px"});
  for(const block of all(".reveal")) { block.classList.add("pending"); appear.observe(block); }
  const onScreen = new IntersectionObserver(entries => {
    for(const entry of entries){
      if(entry.target === $(".app") && !entry.isIntersecting && playing) pause();
      if(entry.target === art) art.classList.toggle("away",!entry.isIntersecting);
    }
  });
  onScreen.observe($(".app"));onScreen.observe(art);
}

const speed = $("#speed");
function showRate(open) {
  $("#rate").hidden = !open;
  speed.setAttribute("aria-expanded",String(open));
  if(open) rate.focus({preventScroll:true});
}
speed.onclick = () => showRate($("#rate").hidden);
rate.oninput = () => {
  speed.textContent = rate.value.replace(".",",")+"×";
  if(playing) started=performance.now()-seconds*1000/rate.value;
};
document.addEventListener("click",e=>{
  if(!e.target.closest("#speed,#rate")) showRate(false);
});
document.addEventListener("keydown",e=>{
  if(e.key==="Escape" && !$("#rate").hidden){showRate(false); speed.focus();}
});
const theme = $("#theme"), systemDark = matchMedia("(prefers-color-scheme: dark)");
let saved;
try { saved=localStorage.getItem("shini-theme"); } catch {}
function paint(){
  const night = saved ? saved==="dark" : systemDark.matches;
  document.documentElement.dataset.mode=night?"dark":"light";
  theme.title=night?"Включить светлую тему":"Включить тёмную тему";
  theme.setAttribute("aria-label",theme.title);
  $('meta[name="theme-color"]').content=night?"#0e111b":"#ffffff";
  lake(night);
}
theme.onclick=()=>{
  saved=document.documentElement.dataset.mode==="dark"?"light":"dark";
  try{localStorage.setItem("shini-theme",saved);}catch{}
  paint();
};
systemDark.addEventListener("change",paint);
new ResizeObserver(paint).observe($(".copy"));
paint();

// A deterministic, low-resolution landscape. The waterline stays behind the demo.
function lake(dark){
  const c=$("canvas"), ctx=c.getContext("2d");
  const w=c.width=Math.round(c.clientWidth/3), h=c.height=220;
  const horizon=151, narrow=w<310;
  let seed=136;
  const rand=()=> (seed=seed*16807%2147483647)/2147483647;
  function box(x,y,a,b,color){
    ctx.fillStyle=color;
    ctx.fillRect(Math.floor(x),Math.floor(y),Math.ceil(a),Math.ceil(b));
  }
  const sky=ctx.createLinearGradient(0,0,0,horizon);
  (dark?["#0e111b","#151e3b","#334987","#947caa"]:["#fff","#edf6ff","#bfddff","#fff2df"]).forEach((col,i)=>sky.addColorStop(i/3,col));
  box(0,0,w,h,sky);
  if(dark){
    for(let i=0;i<w*.37;i++){
      const x=rand()*w,y=rand()*105;
      if(!narrow && Math.abs(x-w/2)>w*.28) box(x,y,1,1,rand()<.8?"#ffffff68":"#fff");
    }
  }
  const sunX=w*.87,sunY=narrow?116:78;
  for(let i=-9;i<=9;i++){
    const r=Math.round(Math.sqrt(90-i*i)*c.clientHeight/h*w/c.clientWidth);
    box(sunX-r,sunY+i,2*r,1,dark?"#fff1c5":"#ffbd73");
  }
  for(let n=0;n<19;n++){
    const x=rand()*w,y=45+rand()*80;
    if(Math.abs(x-w/2)<w*.23) continue;
    for(let i=0;i<8;i++) box(x+rand()*32,y-rand()*3,rand()*19,1+rand()*2,dark?"#c8beff12":"#ffffff77");
  }
  const mountains=dark?["#4d5589","#303f71","#202e58"]:["#a3c4ed","#779fd7","#487ab8"];
  mountains.forEach((col,j)=>{
    let noise=0;
    for(let x=0;x<w;x++){
      noise=noise*.91+rand()*2-1;
      const side=Math.abs(2*x/w-1);
      const peak=1-Math.abs((x/36+j*.62)%2-1);
      const rise=(narrow?.51:1)*(12+(side**2)*47+peak*15-j*13)+noise;
      const y=horizon-rise;
      box(x,y,1,Math.max(1,rise+1),col);
      if(j===0 && peak>.65)box(x,y,1,(peak-.65)*25*rand()+1,dark?"#8686b1":"#ecf6ff");
    }
  });
  box(0,horizon,w,69,dark?"#233767":"#87bfee");
  for(let i=0;i<w*2;i++){
    const x=rand()*w;
    box(x,horizon+rand()*67,rand()*11,1,Math.abs(x-sunX)<10?"#ffdfa894":rand()<.5?"#fff3":"#183a741c");
  }
  const pine=dark?["#18264a","#0b142d","#080e1c"]:["#34639e","#20487b","#102f56"];
  for(let j=0;j<3;j++){
    for(let x=0;x<w;x++){
      const edge=Math.min(x,w-x);
      if(edge>w*(.27-j*.045)) continue;
      const y=145+j*26+edge*.28+Math.sin(x*.12)*3;
      box(x,y,1,h-y,pine[j]);
      if(rand()>.26)continue;
      const size=Math.round((7+rand()**2*(23+j*16))*(1-edge/w*2));
      for(let k=0;k<size;k++){
        const r=Math.floor(k*.17*(.62+(k%7)/14));
        box(x-r,y-size+k,1+2*r,2,pine[j]);
      }
    }
  }
  for(const [x,y] of [[.126,71],[.153,67],[.17,76]]){
    for(let i=-3;i<=3;i++)box(w*x+i,y+(narrow?44:0)+Math.max(0,2-Math.abs(i)),1,1,dark?"#cad8ff":"#35567a");
  }
}
