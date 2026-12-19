import mascot from "../Packaging/Shini.svg?raw";
import { createSignal, createMemo, createEffect, For, Show, onMount, onCleanup, untrack } from "solid-js";
import { Button } from "@kobalte/core/button";

import { Popover } from "@kobalte/core/popover";
import { Menu, ChoiceStrip as Strip, IconButton, SearchField } from "./controls";
import { Catalog } from "./catalog";
import { TranscriptFilters, Projects, speakerColor } from "./filters";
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
  return <Menu grouped class="meetingActions" label="Действия со встречей" items={items()}/>;
}
function Sidebar() {
  const [query, change] = createSignal(desk().query);
  function search(text) { change(text); post("search",text); }
  createEffect(() => { if (!desk().query && document.activeElement!==librarySearch) change(""); });
  function move(e) {
    if (e.defaultPrevented || e.target.closest('[role="menu"]') || !["ArrowDown","ArrowUp"].includes(e.key)) return;
    e.preventDefault();
    const rows = [...document.querySelectorAll(".meetingLink")];
    const index = rows.findIndex(r=>r.getAttribute("aria-current")==="true");
    const row = rows[Math.max(0,Math.min(rows.length-1,index+(e.key==="ArrowUp"?-1:1)))];
    row?.click(); row?.focus();
  }
  return <aside>
    <div class="brand"><span class="mark" aria-hidden="true" innerHTML={mascot}/>Shini
      <IconButton icon={state().dark?"sun":"moon"} label="Сменить тему" onClick={()=>post("theme",state().dark?"Светлая":"Тёмная")}/>
    </div>
    <Button class="primary record" disabled={desk().busy} onClick={()=>post("record")}><div class="rec"/>Новая запись<kbd>⌘N</kbd></Button>
    <For each={[["arrow-down-to-line","Импорт записи","import"],["calendar-days","Календарь","agenda"],["list-checks","Мои обещания","commitments"]]}>{([icon,title,key]) =>
      <Button class="nav" disabled={desk().busy} onClick={()=>post(key)}><Glyph name={icon}/>{title}</Button>
    }</For>
    <Show when={desk().updates}><Button class="nav" onClick={()=>post("updates")}>Обновления · {desk().updates}</Button></Show>
    <div class="listTitle">Встречи <small>{desk().items.length}</small>
      <div class="spacer"/>
      <Show when={desk().projects.length>1 || desk().project}><Projects/></Show>
      <Menu label="Действия с библиотекой" items={[
        ["Черновики решений",()=>post("filter","Черновики")],["Обновления агентам",()=>post("updates")],
        ["Веб-кабинет всех встреч…",()=>post("archive","web")],["Архив JSON…",()=>post("archive","json")]
      ]}/>
    </div>
    <SearchField label="Поиск по встречам" inputRef={el => librarySearch=el} value={query()} change={search} hint="⌘F"/>
    <Strip label="Состояние встреч" items={["Все","Без текста","Без итогов"]} active={desk().filter} choose={v=>post("filter",v)}/>
    <Show when={desk().project}><Button class="link applied" title={"Все проекты · "+desk().project} onClick={()=>post("folder","")}><Glyph name="folder"/><span>{desk().project}</span><Glyph name="x"/></Button></Show>
    <Show when={desk().filter==="Черновики"}><Button class="link applied" onClick={()=>post("filter","Все")}>Черновики<Glyph name="x"/></Button></Show>
    <div class="meetings" onKeyDown={move} onContextMenu={e=>{
      const key=e.target.closest(".meetingRow")?.querySelector(".rowActions");
      if(key){e.preventDefault();key.click()}
    }}>
      <For each={desk().items}>{item => <div class="meetingRow" classList={{chosen:item.id===page()?.id && !settings()}}>
        <Button class="meetingLink" title={item.project+" · "+item.title} aria-current={item.id===page()?.id}
          onClick={()=>{configure("");post("select",item.id)}}>
          <Glyph name={item.warning?"triangle-alert":item.audio?"audio-lines":"file-text"}/>
          <div><b>{item.title}</b><small>{item.date} · {item.status}</small></div>
        </Button>
        <Menu class="rowActions" label={"Действия · "+item.title} items={[
          ["Открыть встречу",()=>post("select",item.id)],
          ["Изменить встречу…",()=>post("rowEdit",item.id)],
          ["Сохранить Markdown…",()=>post("rowSave",item.id)],
          item.audio && ["Показать аудио",()=>post("rowAudio",item.id)],
          item.audio && ["Удалить аудио…",()=>post("rowRemoveAudio",item.id)],
          ["Удалить встречу…",()=>post("rowRemove",item.id)]
        ]}/>
      </div>}</For>
      <Show when={!desk().items.length}><p>{desk().total?"Совпадений нет":"Здесь появятся записи"}</p></Show>
    </div>
    <Button class="nav settingsKey" aria-pressed={!!settings()} onClick={()=>options()}><Glyph name="settings"/>Настройки<kbd>⌘,</kbd></Button>
  </aside>;
}

function MeetingMark() {
  return <Button class="meetingMark" aria-label="Метки и заметки" onClick={()=>page().flags.length?navigate("Метки"):post("edit")}>
    <span aria-hidden="true" innerHTML={mascot}/>
  </Button>;
}

function filteredLines() {
  const query = term().trim().toLowerCase();
  return page().lines.filter(l=>(!person() || l.key===person()) &&
    (!query || (l.name+" "+l.text).toLowerCase().includes(query)));
}

function Header() {
  const [editing, edit] = createSignal(false);
  let title;
  createEffect(()=>{ page().id; edit(false); });
  return <>
    <header>
      <div class="headline">
        <div class="meta"><Glyph name="folder"/>{page().project}</div>
        <Show when={editing()} fallback={<Button class="title" title="Переименовать встречу" onClick={()=>{edit(true);title?.select()}}>
          <span>{page().title}</span><Glyph name="pencil"/></Button>}>
          <input ref={title} class="title" aria-label="Название встречи" value={page().title}
            onBlur={()=>edit(false)} onKeyDown={e=>{
              if(e.key==="Escape") edit(false);
              if(e.key==="Enter" && e.currentTarget.value.trim()){post("title",e.currentTarget.value);edit(false)}
            }}/>
        </Show>
        <div class="date">{[page().date,page().source,page().audio?page().duration:page().phase].filter(Boolean).join("   ·   ")}</div>
      </div>
      <MeetingMark/><Show when={page().id} keyed>{_id=> <MeetingMenu/>}</Show>
    </header>
    <div class="tabs">
      <For each={[page().overview && "Итоги","Транскрипция","chat",page().decisions.length && "В проект",page().flags.length && "Метки"].filter(Boolean)}>{tab =>
        <Button aria-pressed={tab===panel()} onClick={()=>navigate(tab)}>
          <Show when={tab==="chat"} fallback={tab}><Glyph name="message-circle"/>ИИ-чат</Show>
        </Button>
      }</For>
      <div class="spacer"/>
      <Show when={panel()==="Транскрипция"}>
        <IconButton icon={searching()?"x":"search"} label="Поиск по тексту" onClick={()=>{find("");showSearch(!searching());document.querySelector(".lineQuery")?.focus()}}/>
      </Show>
      <Show when={["Итоги","Транскрипция"].includes(panel())}>
        <IconButton icon="copy" label={panel()==="Итоги"?"Скопировать конспект":"Скопировать видимые реплики"}
          disabled={panel()==="Транскрипция" && !filteredLines().length}
          onClick={()=>panel()==="Итоги"?post("copyRecap"):post("copyLines",filteredLines().map(l=>l.id).join(","))}/>
      </Show>
    </div>
    <Show when={page().hit && panel()!=="chat"}><Button class="link snippet" onClick={()=>reveal(page().hit)}>В расшифровке · {page().snippet}</Button></Show>
  </>;
}

function Point(p) {
  return <div class="point">
    <div>
      <Show when={p.full}><b>{p.item.title}</b><small> · {p.item.status}</small></Show>
      <p>{p.item.text}</p>
      <small>{[p.item.owner,p.item.due].filter(Boolean).join(" · ")}</small>
    </div>
    <Show when={p.item.time}><Button class="time" onClick={()=>reveal(p.item.line)}>{p.item.time}</Button></Show>
  </div>;
}
function Recap() {
  return <div class="recap">
    <Show when={page().skipped}><p>Архив неполный. Проверьте версии решений в проекте.</p></Show>
    <p class="lead">{page().overview}</p>
    <Show when={page().topics.length}><h2>Что обсудили</h2>
      <For each={page().topics}>{t=><><h3>{t.title}</h3><p>{t.text}</p></>}</For>
    </Show>
    <Show when={!page().topics.length && page().chapters.length}><h2>Ход встречи</h2>
      <For each={page().chapters}>{item=><Point item={item}/>}</For>
    </Show>
    <For each={page().groups}>{group=><><h2>{group.title}</h2><For each={group.items}>{item=><Point item={item}/>}</For></>}</For>
    <Show when={page().questions.length}><h2>Открытые вопросы</h2>
      <ul><For each={page().questions}>{q=><li>{q}</li>}</For></ul>
    </Show>
    <Show when={page().notes}><h2>Мои заметки</h2><p>{page().notes}</p></Show>
  </div>;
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
              <Button class="speaker" onClick={()=>post("correct",l.id)}><div class="dot" style={{background:speakerColor(people().findIndex(r=>r[0]===l.key))}}/>{l.name}{l.mixed?" · проверить голоса":""}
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
    <Header/>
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
    <Show when={panel()==="Итоги"}><div class="scroll"><Recap/></div></Show>
    <Show when={panel()==="В проект"}><div class="scroll">
      <Button class="primary" onClick={()=>post("decisions")}>Проверить решения и версии</Button>
      <For each={page().decisions}>{item=><Point full item={item}/>}</For>
    </div></Show>
    <Show when={panel()==="Метки"}><div class="scroll">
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
  function focusSearch() {
    const field = settings() ? document.querySelector(".prefsSearch input") : librarySearch;
    field?.focus(); field?.select();
  }
  createEffect(()=>{
    const d=desk(), m=d.page;
    untrack(()=>{
      if(previous!==m?.id || overview!==m?.overview){
        previous=m?.id;overview=m?.overview;
        clearFilters();focusLine("");
        navigate(m?.overview?"Итоги":"Транскрипция");
        queueMicrotask(()=>{document.querySelector(".paper .scroll")?.scrollTo(0,0);
          document.querySelector(".chosen")?.scrollIntoView({block:"nearest"})});
      }
      if(panel()==="Метки" && !m?.flags.length) navigate("Транскрипция");
      if(request!==d.options && d.options) options();
      request=d.options;
      if(focus!==d.focus && d.focus){
        if(d.anchor==="find"){focusSearch()}
        else if(d.anchor && m) reveal(d.anchor);
      }
      focus=d.focus;
    });
  });
  const hotkey=e=>{
    if(e.metaKey && e.key.toLowerCase()==="f"){e.preventDefault();focusSearch()}
    if(!e.defaultPrevented && e.key==="Escape" && settings() && !document.querySelector(".surface")) navigate(panel());
  };
  onMount(()=>window.addEventListener("keydown",hotkey));
  onCleanup(()=>window.removeEventListener("keydown",hotkey));
  return <div class="workspace" classList={{configuring:!!settings()}}>
    <Show when={!settings()} fallback={<Settings section={settings()} choose={configure} close={()=>navigate(panel())}/>}>
      <Sidebar/>
      <Show when={page()} fallback={<div class="welcome">
        <TapePlaceholder/>
        <h1>{desk().total?"Совпадений нет":"Первая встреча"}</h1>
        <Show when={!desk().total} fallback={<Button class="link" onClick={()=>post("reset")}>Все встречи</Button>}>
          <p>Начните запись или импортируйте аудиофайл.</p>
          <Button class="link" onClick={()=>post("example")}>Открыть пример</Button>
          <Button onClick={()=>post("access")}>Проверить доступ</Button>
        </Show>
      </div>}>
        <Document chat={p.chat}/>
      </Show>
    </Show>
  </div>;
}
function TapePlaceholder(){return <Glyph name="audio-lines"/>}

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
