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
const coverWave = waveform($(".edge .signal"), 174);
const wave = waveform($(".timeline"), 86);
const hoverWave = $(".edge .signal");
hoverWave.addEventListener("pointermove", e => {
  if (reduced.matches || !fine.matches) return;
  const x = e.offsetX / hoverWave.clientWidth * coverWave.length;
  for (const [i,bar] of coverWave.entries()) {
    const influence = Math.max(0, 1 - Math.abs(i-x)/15);
    bar.style.fill = influence > 0 ? "#254ef4" : "";
    bar.style.transform = "scaleY(" + (1 + influence) + ")";
  }
});
hoverWave.addEventListener("pointerleave", () => {
  for (const bar of coverWave) { bar.style.fill = ""; bar.style.transform = ""; }
});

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
  started = performance.now() - seconds*1000;
  player.setAttribute("aria-label","Пауза");
  player.querySelector("use").setAttribute("href","#pause");
  ticker = setInterval(() => {
    position((performance.now() - started)/1000);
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
