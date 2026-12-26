import { Rail, Day, badge } from "./studio/Day";
import { Library } from "./studio/Library";
import { Queue, Recap } from "./studio/Review";
import { createSignal, createMemo, createEffect, For, Show, onMount, onCleanup, untrack } from "solid-js";
import { Button } from "@kobalte/core/button";

import { Popover } from "@kobalte/core/popover";
import { Menu, ChoiceStrip as Strip, IconButton } from "./controls";
import { Catalog } from "./catalog";
import { TranscriptFilters, speakerColor } from "./filters";
import { Settings } from "./settings";
import { Glyph, desk, state, post } from "./bridge";

const page = () => desk().page;
const prefs = () => desk().settings;
const [panel, setPanel] = createSignal("");
const [settings, configure] = createSignal("");
const [target, focusLine] = createSignal("");
const [person, filterPerson] = createSignal("");
const [term, find] = createSignal("");
const [searching, showSearch] = createSignal(false);
let librarySearch;

function navigate(value) {
  configure("");
  setPanel(value);
  post("panel", value);
}
function options(section = "Приложение") {
  configure(section);
  post("panel", "settings");
}
function clearFilters() {
  filterPerson(""); find(""); showSearch(false);
}
function reveal(line) {
  clearFilters();
  if (!page().lines.some(l => l.id === line)) post("reading", "Обе дорожки");
  navigate("Транскрипция");
  focusLine(line);
  queueMicrotask(() => document.getElementById(line)?.scrollIntoView({block:"center"}));
}
function MeetingMenu() {
  const items = createMemo(()=>{
    const m = page();
    const tools = [
      m.voices && [prefs().voices ? "Уточнить голоса…" : "Настроить голоса…",()=>post("voices"),false,"audio-waveform"],
      m.pair && ["Один на один…",()=>post("pair"),false,"messages-square"],
      m.merge && ["Объединить участников…",()=>post("merge"),false,"users"],
      m.count && ["Применить словарь…",()=>post("normalize"),false,"book-open"]
    ].filter(Boolean);
    return [
      ["Изменить встречу и заметки…",()=>post("edit"),false,"pencil"],
      m.decisions.length && ["Решения и версии…",()=>post("decisions"),false,"folder"],
      m.overview && ["Обновить конспект…",()=>post("refresh"),!m.refresh,"sparkles"],
      tools.length===1 ? tools[0] : tools.length && {group:"Голоса и текст",icon:"users",items:tools},
      {group:"Экспорт и копирование",icon:"file-down",items:[
        m.count && ["Скопировать для агента…",()=>post("brief"),false,"copy"],
        ["Markdown…",()=>post("export","md"),false,"file-text"],
        ["JSON…",()=>post("export","json"),false,"file-down"],
        ["Веб-кабинет…",()=>post("export","web"),false,"panel-right"]
      ]},
      m.audio ? {group:"Файлы и удаление",icon:"folder-open",items:[
        ["Показать аудио",()=>post("audio"),false,"folder-open"],
        ["Удалить аудио…",()=>post("removeAudio"),false,"volume-x",true],
        ["Удалить встречу…",()=>post("remove"),!m.remove,"trash-2",true]
      ]} : ["Удалить встречу…",()=>post("remove"),!m.remove,"trash-2",true]
    ];
  });
  return <Menu grouped disabled={desk().busy} class="meetingActions" label="Действия со встречей" items={items()}/>;
}
function filteredLines() {
  const query = term().trim().toLowerCase();
  return page().lines.filter(l=>(!person() || l.key===person()) &&
    (!query || (l.name+" "+l.text).toLowerCase().includes(query)));
}

function Header(p) {
  const [editing, edit] = createSignal(false);
  let title;
  const tabs=()=>[page().overview && "Итоги","Заметки","Расшифровка"].filter(Boolean);
  return <>
    <div class="docTop">
      <Button class="subtle" onClick={p.back}><Glyph name="arrow-left"/>{p.from}</Button>
      <div class="spacer"/>
      <Button class="outline" aria-pressed={panel()==="chat"} onClick={()=>navigate(panel()==="chat"?(page().overview?"Итоги":"Транскрипция"):"chat")}>
        <Glyph name="sparkles"/>{panel()==="chat"?"Закрыть чат":"Спросить ИИ"}
      </Button>
      <MeetingMenu/>
    </div>
    <div class="meetingHeading">
      <div class="headline">
        <Show when={editing()} fallback={<Button class="title" disabled={desk().busy} title="Переименовать встречу" onClick={()=>{edit(true);title?.select()}}>
          <span>{page().title}</span><Glyph name="pencil"/></Button>}>
          <input ref={title} class="title" aria-label="Название встречи" value={page().title}
            onBlur={()=>edit(false)} onKeyDown={e=>{
              if(e.key==="Escape") edit(false);
              if(e.key==="Enter" && !desk().busy && e.currentTarget.value.trim()){post("title",e.currentTarget.value);edit(false)}
            }}/>
        </Show>
        <div class="date">{[page().date,page().source,page().seconds?Math.ceil(page().seconds/60)+" мин":null,page().project].filter(Boolean).join("　·　")}</div>
      </div>
    </div>
    <div class="docTabs">
      <Strip class="readingTabs" label="Встреча" items={tabs()}
        active={panel()==="Транскрипция"?"Расшифровка":panel()} choose={t=>navigate(t==="Расшифровка"?"Транскрипция":t)}/>
      <div class="spacer"/>
      <Show when={panel()==="Транскрипция"}>
        <IconButton icon={searching()?"x":"search"} label="Поиск по тексту" onClick={()=>{find("");showSearch(!searching());document.querySelector(".lineQuery")?.focus()}}/>
      </Show>
      <Show when={panel()==="Итоги" && badge(desk().team.review?.status)}>
        <span class="pill" classList={{accepted:desk().team.review.status!=="draft"}}><Glyph name="file-pen-line"/>{badge(desk().team.review.status)}</span>
      </Show>
      <Show when={["Итоги","Транскрипция"].includes(panel())}>
        <IconButton icon="copy" label={panel()==="Итоги"?"Скопировать конспект":"Скопировать видимые реплики"}
          disabled={desk().busy || panel()==="Транскрипция" && !filteredLines().length}
          onClick={()=>panel()==="Итоги"?post("copyRecap"):post("copyLines",filteredLines().map(l=>l.id).join(","))}/>
      </Show>
    </div>
    <Show when={page().hit && panel()!=="chat"}><Button class="link snippet" onClick={()=>reveal(page().hit)}>В расшифровке · {page().snippet}</Button></Show>
  </>;
}

function Transcript() {
  const people = createMemo(()=>Array.from(new Map(page().lines.map(l=>[l.key,l.name]))));
  const shown = createMemo(filteredLines);
  createEffect(()=>{ if(!people().some(([key])=>key===person())) filterPerson(""); });
  createEffect(()=>{
    const id=target();
    if (id && shown().some(l=>l.id===id)) queueMicrotask(()=>document.getElementById(id)?.scrollIntoView({block:"center"}));
  });
  return <>
    <div class="tools">
      <Show when={page().step}>
        <Button class="primary" title={page().engine} disabled={desk().busy} onClick={()=>post("next")}><Glyph name="sparkles"/>{page().step}</Button>
      </Show>
      <Show when={page().both || people().length>1 || page().reading!=="Фильтр эха" || person()}>
        <TranscriptFilters people={people()} person={person()} choose={filterPerson}/>
      </Show>
    </div>
    <Show when={searching()}><input class="lineQuery" placeholder="Найти слова или имя" value={term()} onInput={e=>find(e.currentTarget.value)}
      onKeyDown={e=>{if(e.key==="Escape"){find("");showSearch(false)}}}/></Show>
    <div class="scroll">
      <Show when={page().notes}><details><summary>Мои заметки</summary><p>{page().notes}</p></details></Show>
      <Show when={!shown().length}><p>{page().count?"Нет подходящих реплик":page().audio?"Пока нет текста. Проверьте запись в плеере.":"Нет звука и расшифровки."}</p></Show>
      <For each={shown()}>{(l,i)=>{
        const starts = () => {
          const prev=shown()[i()-1];
          return !prev || term() || prev.key!==l.key || l.at-prev.end>2 || Math.floor(prev.at/60)!==Math.floor(l.at/60);
        };
        return <div class="speech" id={l.id} classList={{highlight:target()===l.id, turn:!!starts()}}>
          <Button class="time" disabled={!page().audio} onClick={()=>post("play",String(l.at))}>{l.time}</Button>
          <div>
            <Show when={starts() || l.mixed || l.reviewVoice}>
              <Button class="speaker" disabled={desk().busy} onClick={()=>post("correct",l.id)}><div class="dot" style={{background:speakerColor(people().findIndex(r=>r[0]===l.key))}}/>{l.name}{l.mixed?" · проверить голоса":""}
                <Show when={l.reviewVoice}><span class="voiceHint">Есть подсказка имени</span></Show>
              </Button>
            </Show>
            <p onClick={e=>{
              if(!window.getSelection()?.isCollapsed || !l.times) return;
              const node=document.caretRangeFromPoint?.(e.clientX,e.clientY);
              if(node?.startContainer!==e.currentTarget.firstChild) return;
              const index=l.text.slice(0,node.startOffset).split(" ").length-1;
              if(l.times[index]!=null) post("play",String(Math.max(0,l.times[index]-.12)));
            }}>{l.text}</p>
          </div>
          <div class="lineMenu" classList={{marked:l.marked}}>
            <Show when={l.marked}><Glyph name="bookmark"/></Show>
            <Menu label={"Реплика "+l.time} items={[
              ["Исправить текст или имя…",()=>post("correct",l.id),false,"pencil"],
              [l.marked?"Снять метку":"Поставить метку",()=>post("flag",l.id),false,"bookmark"],
              ["В проект…",()=>post("propose",l.id),false,"folder"]
            ]}/>
          </div>
        </div>;
      }}</For>
    </div>
  </>;
}

function Document(p) {
  return <div class="paper">
    <Header back={p.back} from={p.from}/>
    <Show when={page().warnings.length && panel()!=="chat"}>
      <details class="warning"><summary>Проверить запись · {page().warnings.length}</summary>
        <p>{page().warnings.join("\n")}</p><Button onClick={()=>post("access")}>Проверить доступ</Button>
      </details>
    </Show>
    <Show when={panel()==="chat"}>
      <div class="tools">
        <Strip label="Контекст" items={["Встреча","Проект"]} active={state().project?"Проект":"Встреча"} choose={v=>post("scope",v==="Проект"?"project":"meeting")}/>
        <Show when={state().project}><small>{page().project}</small></Show>
      </div>
      <p.chat/>
    </Show>
    <Show when={panel()==="Транскрипция"}><Transcript/></Show>
    <Show when={panel()==="Итоги" && desk().team.review}><Recap reveal={reveal}/></Show>
    <Show when={panel()==="Заметки"}><div class="scroll personal">
      <div class="sectionLabel"><h2>Личные заметки</h2><IconButton icon="pencil" disabled={desk().busy} label="Редактировать заметки" onClick={()=>post("edit")}/></div>
      <p>{page().notes||"Добавьте заметку. В текст для команды она не попадёт."}</p>
      <Show when={page().flags.length}><h2>Метки</h2></Show>
      <For each={page().flags}>{item=><div class="point">
        <Button class="time" disabled={!page().audio} onClick={()=>post("play",String(item.at))}>{item.time}</Button>
        <p>{item.text}</p><Show when={item.line}><Button class="link" onClick={()=>reveal(item.line)}>К реплике</Button></Show>
      </div>}</For>
    </div></Show>
    <Show when={page().audio && panel()!=="chat"}><Player/></Show>
  </div>;
}

export function ModelButton() {
  const [open, change] = createSignal(false);
  return <Popover open={open()} onOpenChange={change} placement="top-start" gutter={10}>
    <Popover.Trigger class="model" disabled={state().locked} title={state().model}>
      <Glyph name={state().cloud?"cloud":"cpu"}/><span>{state().model}</span><Glyph name="chevron-down"/>
    </Popover.Trigger>
    <Popover.Portal><Popover.Content class="surface chooser">
      <Popover.Title>Модель чата</Popover.Title>
      <Catalog close={()=>change(false)}/>
      <Button class="link" onClick={()=>{change(false);options("Модели чата")}}><Glyph name="settings"/>Настроить модели</Button>
    </Popover.Content></Popover.Portal>
  </Popover>;
}
export function Workspace(p) {
  let previous, overview, request, focus;
  const [route,go]=createSignal(desk().openDocument?"meeting":"Сегодня");
  const [from,back]=createSignal("Все встречи");
  const [size,resize]=createSignal(window.innerWidth);
  const [small,collapse]=createSignal(false);
  const [drawer,expand]=createSignal(false);
  const compact=()=>size()<=945;
  function toggle() { if(compact())expand(!drawer());else collapse(!small()); }
  function showRoute(name,project="") {
    configure("");go(name);expand(false);
    post("panel","home");
    post("projectView",project);
  }
  function leave() { post("panel","home");go(from()); }
  function folder(project) { showRoute("Все встречи",project); }
  function open(id,line="") { post("openItem",id+"|"+line); }
  function focusSearch() {
    if (!settings()) {
      if(route()!=="Все встречи")folder("");
      expand(false);
    }
    queueMicrotask(()=>{
      const field = settings() ? document.querySelector(".prefsSearch input") : librarySearch;
      field?.focus(); field?.select();
    });
  }
  createEffect(()=>{
    const d=desk(), m=d.page;
    untrack(()=>{
      if(previous!==m?.id || overview!==m?.overview){
        previous=m?.id;overview=m?.overview;
        clearFilters();focusLine("");
        setPanel(m?.overview?"Итоги":"Транскрипция");
        if(!m && route()==="meeting")go("Все встречи");
        queueMicrotask(()=>document.querySelector(".paper .scroll")?.scrollTo(0,0));
      }
      if(request!==d.options && d.options && (request!==undefined || !d.openDocument)) options();
      request=d.options;
      if(focus!==d.focus && d.focus){
        if(d.anchor==="find"){focusSearch()}
        else if(d.anchor && m) {
          if(route()!=="meeting")back(route());
          expand(false);go("meeting");
          if(d.anchor==="open")navigate(m.overview?"Итоги":"Транскрипция");
          else reveal(d.anchor);
        }
      }
      focus=d.focus;
    });
  });
  const hotkey=e=>{
    if(document.querySelector("dialog[open]"))return;
    if(e.metaKey && ["k","f"].includes(e.key.toLowerCase())){e.preventDefault();focusSearch()}
    if(!e.defaultPrevented && e.key==="Escape" && !document.querySelector(".surface")){
      if(drawer())expand(false);
      else if(settings())navigate(panel());
      else if(route()==="meeting" && !e.target.closest("input,textarea,[contenteditable]"))leave();
    }
  };
  const measure=()=>{resize(window.innerWidth);expand(false)};
  onMount(()=>{window.addEventListener("keydown",hotkey);window.addEventListener("resize",measure)});
  onCleanup(()=>{window.removeEventListener("keydown",hotkey);window.removeEventListener("resize",measure)});
  return <div class="workspace studio" classList={{configuring:!!settings(),folded:small()||compact(),drawer:drawer()}}>
    <Show when={!settings()} fallback={<Settings section={settings()} choose={configure} close={()=>navigate(panel())}/>}>
      <Show when={drawer()}><button class="railScrim" onClick={()=>expand(false)} aria-label="Закрыть меню"/></Show>
      <Show when={!(compact()||small()) || drawer()}>
        <Rail route={route()} toggle={toggle} search={focusSearch} go={showRoute} folder={folder} options={()=>{expand(false);options()}}/>
      </Show>
      <div class="canvas" inert={drawer()?true:undefined}>
        <Show when={small()||compact()}><IconButton class="unfold" label="Показать меню" icon="panel-left" onClick={toggle}/></Show>
        <Show when={route()==="Сегодня"}><Day open={open} options={options} folder={folder}/></Show>
        <Show when={route()==="Все встречи"}><Library open={open} folder={folder} searchRef={el=>librarySearch=el}/></Show>
        <Show when={route()==="Задачи"||route()==="На проверку"}><Queue tasks={route()==="Задачи"} open={open}/></Show>
        <Show when={route()==="meeting" && page()?.id} keyed>{id=>
          <Document chat={p.chat} from={from()} back={leave}/>
        }</Show>
      </div>
    </Show>
  </div>;
}

const [audio,playing] = createSignal({at:0,active:false});
window.playback = (at,active,error)=>playing({at,active,error});
function Player() {
  const [seek,preview]=createSignal(null);
  const [query,search]=createSignal("");
  const [open,change]=createSignal(false);
  const now=()=>seek()??audio().at;
  const stamp=()=>[Math.floor(now()/60),Math.floor(now()%60)].map(n=>String(n).padStart(2,"0")).join(":");
  const play=at=>post("play",String(at>=page().seconds?0:at));
  return <div class="player">
    <div class="transport">
      <IconButton icon={audio().active?"pause":"play"} label={audio().active?"Пауза":"Слушать"}
        onClick={()=>audio().active?post("pause"):play(now())}/>
      <time>{stamp()}</time>
      <div class="track">
        <input type="range" min="0" max={page().seconds} step="0.1" value={now()} aria-label="Позиция в записи"
          onInput={e=>preview(+e.currentTarget.value)} onChange={e=>{play(+e.currentTarget.value);preview(null)}}/>
        <For each={page().moments}>{pt=><div class="tick" style={{left:(pt.at/page().seconds*100)+"%"}}/>}</For>
      </div>
      <time>{page().duration}</time>
      <Popover placement="top-end" open={open()} onOpenChange={change}>
        <Popover.Trigger class="moments"><Glyph name="list-music"/>Моменты</Popover.Trigger>
        <Popover.Portal><Popover.Content class="surface momentList" aria-label="Моменты">
          <input placeholder="Найти момент" value={query()} onInput={e=>search(e.currentTarget.value)}/>
          <For each={page().moments.filter(pt=>pt.text.toLowerCase().includes(query().toLowerCase()))} fallback={<p>Совпадений нет</p>}>{pt=>
            <Button onClick={()=>{change(false);play(pt.at);if(pt.line) reveal(pt.line)}}><time>{pt.time}</time>{pt.text}</Button>
          }</For>
        </Popover.Content></Popover.Portal>
      </Popover>
    </div>
    <Show when={audio().error}><small>{audio().error}</small></Show>
  </div>;
}
