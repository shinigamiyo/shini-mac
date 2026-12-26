import { For, Show, createEffect, createMemo, createSignal, createUniqueId, on, onCleanup } from "solid-js";
import { Button } from "@kobalte/core/button";
import { ChoiceStrip as Strip, Menu, SearchField } from "../controls";
import { desk, Glyph, post } from "../bridge";
import { Projects } from "../filters";

const filters = ["Все", "Без текста", "Без итогов", "Черновики"];
const names = new Intl.Collator("ru", { numeric: true, sensitivity: "base" });
const plural = new Intl.PluralRules("ru");
const meetings = n => n+" "+({one:"встреча", few:"встречи"}[plural.select(n)] || "встреч");
const date = new Intl.DateTimeFormat("ru", {day:"numeric", month:"short", year:"numeric"});

// One set of gradients per SVG keeps the folded tab and paper visible in both themes.
function BlueFolder() {
  const id = createUniqueId();
  return <svg viewBox="0 0 110 88" aria-hidden="true" class="archive-folder">
    <defs>
      <linearGradient id={id+"b"} x2="0" y2="1">
        <stop stop-color="#96d7f4"/><stop offset="1" stop-color="#469ad4"/>
      </linearGradient>
      <linearGradient id={id+"f"} x2=".12" y2="1">
        <stop stop-color="#d9f5ff"/><stop offset=".31" stop-color="#94d5f8"/><stop offset="1" stop-color="#449bde"/>
      </linearGradient>
      <linearGradient id={id+"l"} x2="1" y2="0">
        <stop stop-color="white" stop-opacity=".3"/><stop offset=".23" stop-color="white" stop-opacity="0"/>
        <stop offset=".85" stop-color="#1076c6" stop-opacity=".14"/><stop offset="1" stop-color="#8bd4ff" stop-opacity=".3"/>
      </linearGradient>
    </defs>
    <rect x="7" y="7" width="96" height="74" rx="11" fill={"url(#"+id+"b)"}/>
    <rect x="21" y="11" width="68" height="45" rx="4" fill="#def2fe" transform="rotate(-4 54 34)"/>
    <rect x="16" y="13" width="67" height="41" rx="4" fill="white" transform="rotate(4 46 32)"/>
    <path d="M7 25Q7 13 19 13H40C49 13 51 24 61 24H92Q103 24 103 36V69Q103 81 91 81H19Q7 81 7 69Z"
      stroke="#ffffffad" stroke-width=".8" fill={"url(#"+id+"f)"}/>
    <rect x="7" y="24" width="96" height="57" rx="11" fill={"url(#"+id+"l)"}/>
    <g fill="#e1f4ff" opacity=".8"><For each={[5,10,7,13,6]}>{(n,i)=>
      <rect x={17+i()*3} y={68-n/2} width="1.7" height={n} rx=".85"/>
    }</For></g>
  </svg>;
}

function Folders(p) {
  const [all, expand] = createSignal(false);
  const folders = createMemo(() => {
    const groups = new Map();
    for (const item of desk().items) {
      if (!item.project) continue;
      const name = item.project;
      const group = groups.get(name) || {name, count:0, recent:0};
      group.count++;
      group.recent = Math.max(group.recent, item.created || 0);
      groups.set(name,group);
    }
    return [...groups.values()].sort((a,b)=>b.recent-a.recent);
  });
  return <Show when={folders().length}>
    <div class="archive-label">Проекты <span>{folders().length}</span>
      <Show when={folders().length>3}>
        <Button aria-expanded={all()} onClick={()=>expand(!all())}>{all()?"Свернуть":"Показать все"}</Button>
      </Show>
    </div>
    <div class="archive-folders">
      <For each={all()?folders():folders().slice(0,3)}>{group =>
        <Button class="archive-tile" title={group.name} onClick={()=>p.folder(group.name)}>
          <div class="archive-cover"><BlueFolder/></div>
          <strong>{group.name}</strong><small>{meetings(group.count)}</small>
        </Button>
      }</For>
    </div>
  </Show>;
}

function Project(p) {
  const [all, expand] = createSignal(false);
  const decisions = () => desk().decided || [];
  const review = () => desk().team?.reviews.find(r=>r.project===desk().project && r.status==="draft");
  createEffect(on(()=>desk().project,()=>expand(false)));
  return <>
    <Show when={decisions().length || review()}>
      <div class="archive-note">Решения прошлых встреч　·　На этом Mac</div>
    </Show>
    <Show when={decisions().length}>
      <div class="archive-label">О чём договорились
        <Show when={decisions().length>2}>
          <Button aria-expanded={all()} onClick={()=>expand(!all())}>{all()?"Свернуть":"Все решения ("+decisions().length+")"}</Button>
        </Show>
      </div>
      <For each={all()?decisions():decisions().slice(0,2)}>{item =>
        <Button class="archive-decision" title="Открыть исходную реплику" onClick={()=>p.open(item.meeting,item.line)}>
          <span><small>{item.date}　·　{item.title}</small>{item.text}</span><Glyph name="arrow-up-right"/>
        </Button>
      }</For>
    </Show>
    <Show when={review()}>{r=>
      <div class="archive-review"><Glyph name="file-pen-line"/>
        <div><b>Итоги на проверке</b><small>{r().title}</small></div>
        <Button class="outline" onClick={()=>p.open(r().id)}><Glyph name="arrow-right"/>Проверить</Button>
      </div>
    }</Show>
  </>;
}

function Row(p) {
  const item = p.item;
  const open = ()=>p.open(item.id);
  const when = item.created ? date.format(item.created) : item.date;
  return <div class="archive-row" onContextMenu={e=>{
    e.preventDefault();
    e.currentTarget.querySelector(".menuKey")?.click();
  }}>
    <Button class="archive-link" title={[item.title,item.project,when,item.duration].filter(Boolean).join(" · ")}
      onClick={open} aria-current={desk().page?.id===item.id}>
      <span class="archive-name">
        <span class="archive-symbol" classList={{warn:item.warning}} aria-label={item.warning?"Есть предупреждение":undefined}>
          <Glyph name={item.warning?"triangle-alert":item.audio?"audio-lines":"file-text"}/>
        </span>
        <span><b>{item.title}</b><small>{[item.project,item.duration!=="00:00"&&item.duration].filter(Boolean).join("  ·  ")}</small></span>
      </span>
      <span>{when}</span>
      <span class="archive-status" title={item.status}>{item.status}</span>
    </Button>
    <Menu class="archive-actions" label={"Действия · "+item.title} items={[
      ["Открыть встречу",open,false,"arrow-up-right"],
      ["Изменить встречу…",()=>post("rowEdit",item.id),desk().busy,"pencil"],
      ["Сохранить Markdown…",()=>post("rowSave",item.id),desk().busy,"file-down"],
      item.audio && ["Показать аудио",()=>post("rowAudio",item.id),desk().busy,"audio-lines"],
      item.audio && ["Удалить аудио…",()=>post("rowRemoveAudio",item.id),desk().busy,"volume-x",true],
      ["Удалить встречу…",()=>post("rowRemove",item.id),desk().busy,"trash-2",true]
    ]}/>
  </div>;
}

export function Library(p) {
  const [query, change] = createSignal(desk().query || "");
  const [view, layout] = createSignal("Список");
  const [sort, order] = createSignal({key:"created",direction:-1});
  const grid = ()=>view()==="Сетка";
  const active = ()=>desk().filter!=="Все" || !!query().trim();
  const rows = createMemo(()=>{
    const {key,direction} = sort();
    return [...desk().items].sort((a,b)=>direction*(key==="created" ? a.created-b.created : names.compare(a[key],b[key])));
  });
  let page, pending, requestedQuery;
  onCleanup(()=>p.searchRef?.(null));
  createEffect(on(()=>desk().project,()=>{
    pending=undefined;
    requestedQuery=undefined;
    if (page) page.scrollTop=0;
  }));
  // A native snapshot can arrive between two keystrokes. Keep the latest
  // edit until it is acknowledged, then accept resets from the sidebar.
  createEffect(()=>{
    const received = desk().query || "";
    if (requestedQuery!==undefined && requestedQuery!==received) return;
    requestedQuery=undefined;
    change(received);
    if (pending!==undefined && pending===received) {
      pending=undefined;
      if(rows().length) p.open(rows()[0].id);
    }
  });
  function search(value) {
    pending=undefined;
    requestedQuery=value;
    change(value);
    post("search",value);
  }
  function accept() {
    if (desk().query!==query()) pending=query();
    else if (rows().length) p.open(rows()[0].id);
  }
  function reset() {
    pending=undefined;
    requestedQuery="";
    change("");
    if (desk().project) p.folder(desk().project);
    else post("reset");
  }
  function move(e) {
    const current=e.target.closest(".archive-link");
    if (!current || e.defaultPrevented) return;
    const buttons=[...page.querySelectorAll(".archive-link")];
    const index=buttons.indexOf(current);
    const columns=grid()?getComputedStyle(current.parentElement.parentElement).gridTemplateColumns.split(" ").length:1;
    const step={ArrowUp:-columns,ArrowDown:columns,Home:-index,End:buttons.length-1-index,
      ...(grid()?{ArrowLeft:-1,ArrowRight:1}:{})}[e.key];
    if (step!==undefined) { e.preventDefault(); buttons[index+step]?.focus(); }
  }
  function heading([key,label]) {
    const sorted=()=>sort().key===key;
    return <Button classList={{ascending:sorted()&&sort().direction===1}}
      aria-label={label+(sorted()?(sort().direction===1?" по возрастанию":" по убыванию"):"")}
      onClick={()=>order({key,direction:sorted()?-sort().direction:key==="created"?-1:1})}>
      {label}<Show when={sorted()}><Glyph name="chevron-down"/></Show>
    </Button>;
  }
  return <section ref={page} class="archive" aria-label="Библиотека встреч">
    <Show when={desk().project}>
      <Button class="archive-back" onClick={()=>p.folder("")}><Glyph name="arrow-left"/>Все встречи</Button>
    </Show>
    <div class="archive-top">
      <h1 title={desk().project}>{desk().project || "Все встречи"}</h1>
      <Button class="outline" disabled={desk().busy} onClick={()=>post("import")}><Glyph name="arrow-down-to-line"/>Импорт записи</Button>
      <Menu class="archive-more" label="Действия с библиотекой" items={[
        ["Мои обещания",()=>post("commitments"),desk().busy,"list-checks"],
        ["Обновления агентам"+(desk().updates?" · "+desk().updates:""),()=>post("updates"),desk().busy,"bell"],
        ["Веб-кабинет всех встреч…",()=>post("archive","web"),desk().busy || !desk().total,"file-text"],
        ["Архив JSON всех встреч…",()=>post("archive","json"),desk().busy || !desk().total,"file-down"]
      ]}/>
    </div>
    <Show when={desk().incomplete}>
      <div class="archive-review" role="status"><Glyph name="triangle-alert"/>
        Часть встреч не удалось прочитать. Решения по проектам временно скрыты.
      </div>
    </Show>
    <Show when={!active() && !desk().query.trim()}>
      <Show when={desk().project} fallback={<Folders folder={p.folder}/>}>
        <Project open={p.open}/>
      </Show>
    </Show>
    <div class="archive-tools">
      <SearchField label="Поиск по встречам" inputRef={p.searchRef} value={query()} change={search} hint="⌘K" accept={accept}/>
      <Show when={desk().projects.some(Boolean)}><Projects/></Show>
      <Menu class="archive-filter" label="Состояние встреч" title={desk().filter==="Все"?"Все статусы":desk().filter}
        items={filters.map(f=>[f==="Все"?"Все статусы":f,()=>post("filter",f),false,desk().filter===f?"check":null])}/>
      <Strip class="archive-layout" label="Вид встреч" items={["Список","Сетка"]} active={view()} choose={layout}
        preview={i=><Glyph name={i?"layout-grid":"list"}/>}/>
    </div>
    <Show when={active()}>
      <div class="archive-matches"><span role="status">Найдено {meetings(rows().length)}</span>
        <Button onClick={reset}>Сбросить фильтры <Glyph name="x"/></Button>
      </div>
    </Show>
    <Show when={rows().length} fallback={<div class="archive-empty">{desk().total?"Совпадений нет":"Здесь появятся записи встреч"}</div>}>
      <Show when={!grid()}>
        <div class="archive-head"><For each={[["title","Встреча"],["created","Дата"],["status","Статус"]]}>{heading}</For></div>
      </Show>
      <div class="archive-rows" classList={{"archive-grid":grid()}} onKeyDown={move}>
        <For each={rows()}>{item=><Row item={item} open={p.open}/>}</For>
      </div>
    </Show>
  </section>;
}
