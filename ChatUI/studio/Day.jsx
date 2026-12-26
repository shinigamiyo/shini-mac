import { For, Show, createMemo, createSignal, onCleanup } from "solid-js";
import { Button } from "@kobalte/core/button";
import { Glyph, desk, state, post } from "../bridge";
import { IconButton } from "../controls";
import { service, logo, waveform } from "./illustrations";
import mascot from "../../Packaging/Light.svg?raw";

export const pending = () => desk().team.reviews.filter(r=>r.status!=="sent");
export const badge = s => ({draft:"Черновик",confirmed:"Проверено",copied:"Скопировано",sent:"Отправлено вручную"})[s];
const tones = ["#2454e8","#7041cd","#087c68","#d2762b"];
function tone(name) {
  let index = 0;
  for (const c of name) index = (index*31+c.codePointAt(0)) >>> 0;
  return tones[index%tones.length];
}
const links = [["calendar-days","Сегодня"],["book-open","Все встречи"],["list-checks","Задачи"],["inbox","На проверку"]];
export function Rail(p) {
  const folders = () => desk().projects.filter(Boolean);
  const idx = () => p.route==="meeting"?"Все встречи":p.route;
  return <aside class="navRail">
    <div class="brand"><span class="mark" aria-hidden="true" innerHTML={mascot}/><b>Shini</b>
      <IconButton icon={state().dark?"sun":"moon"} label="Сменить тему" onClick={()=>post("theme",state().dark?"Светлая":"Тёмная")}/>
      <IconButton icon="panel-left-close" label="Свернуть меню" onClick={p.toggle}/>
    </div>
    <Button class="findAll" onClick={p.search}><Glyph name="search"/>Поиск<kbd>⌘ K</kbd></Button>
    <nav aria-label="Рабочее пространство">
      <For each={links}>{([icon,title])=>
        <Button class="nav" aria-current={idx()===title && !(idx()==="Все встречи" && desk().project)?"page":undefined} onClick={()=>p.go(title)}>
          <Glyph name={icon}/>{title}
          <Show when={title==="На проверку" && pending().length}><span class="counter">{pending().length}</span></Show>
        </Button>}
      </For>
    </nav>
    <div class="railProjects">
      <Show when={folders().length}>
        <div class="groupLabel">Проекты</div>
        <For each={folders()}>{folder=>
          <Button class="nav" aria-current={folder===desk().project && idx()==="Все встречи"?"page":undefined}
            onClick={()=>p.folder(folder)} title={folder}>
            <span style={{color:tone(folder)}}><Glyph name="folder"/></span><span class="cut">{folder}</span>
          </Button>}
        </For>
      </Show>
    </div>
    <Show when={desk().updates}><Button class="nav" onClick={()=>post("updates")}><Glyph name="bell"/>Обновления · {desk().updates}</Button></Show>
    <Button class="nav" onClick={p.options}><Glyph name="settings"/>Настройки<kbd>⌘ ,</kbd></Button>
    <div class="privacy"><Glyph name="hard-drive"/>Записи на этом Mac</div>
  </aside>;
}
function clock(time) {return new Date(time).toLocaleTimeString("ru-RU",{hour:"2-digit",minute:"2-digit"});}
function day(time) {
  const value = new Date(time).toLocaleDateString("ru-RU",{weekday:"long",day:"numeric",month:"long"});
  return value.charAt(0).toUpperCase()+value.slice(1);
}
function when(from, now) {
  const min = Math.ceil((from-now)/60000);
  if(min<=0)return "Идёт сейчас";
  if(min>=60)return "Следующая встреча";
  return "Через "+min+" "+({one:"минуту",few:"минуты",many:"минут"}[new Intl.PluralRules("ru").select(min)]||"минут");
}
function Provider(p) {
  const index = () => service.indexOf(p.label);
  return <span class="provider"><Show when={index()>=0} fallback={<Glyph name="calendar-days"/>}>
    <span aria-hidden="true" innerHTML={'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'+logo[index()]+'</svg>'}/>
  </Show>{p.label}</span>;
}
export function Day(p) {
  const [now,tick]=createSignal(Date.now());
  const timer = setInterval(()=>tick(Date.now()),15000);
  onCleanup(()=>clearInterval(timer));
  const rows = createMemo(()=>desk().today.filter(m=>m.to>now()).map(m=>({
    ...m,start:clock(m.from),end:clock(m.to),min:Math.round((m.to-m.from)/60000)
  })));
  const next=()=>rows()[0];
  const review=()=>pending().find(r=>r.remindAt<=now());
  const handle=m=>post("appointment",m.id);
  const connect=()=>post("agenda");
  const record=()=>post("record");
  return <div class="today">
    <div class="dayHeading">
      <div><h1>Сегодня</h1><div class="subline">{day(now())}</div></div>
      <Show when={next()} fallback={<Button class="outline" disabled={desk().busy} onClick={()=>post("import")}><Glyph name="arrow-down-to-line"/>Импорт записи</Button>}>
        <Button class="outline" disabled={desk().busy} onClick={record} title="⌘ N"><Glyph name="plus"/>Новая запись</Button>
      </Show>
    </div>
    <div class="signal">
      <div class="wave" aria-hidden="true" innerHTML={waveform}/>
      <Show when={next()} fallback={<>
        <span class="eyebrow"><Glyph name="audio-lines"/>Запись на Mac</span>
        <h2>Новая встреча</h2>
        <div class="details">Созвон или разговор в комнате</div>
        <div class="actionLine">
          <Button class="inkBtn" disabled={desk().busy} onClick={record} title="Выбрать источник звука"><Glyph name="mic"/>Новая запись<kbd>⌘ N</kbd></Button>
          <Button class="subtle" disabled={desk().busy} onClick={()=>post("access")}><Glyph name="sliders-horizontal"/>Проверить доступ</Button>
        </div>
      </>}>
        {event=><>
          <span class="eyebrow"><span class="pulse"/>{when(event().from,now())}</span>
          <h2 title={event().title}>{event().title}</h2>
          <div class="details"><Glyph name="clock"/>{event().start} – {event().end}<span class="sep"/><Provider label={event().service}/></div>
          <div class="actionLine">
            <Button class="inkBtn" disabled={desk().busy} onClick={()=>handle(event())}><Glyph name="arrow-up-right"/>Открыть встречу</Button>

            <Show when={event().invited}><span class="nInvited">{event().invited} {new Intl.PluralRules("ru").select(event().invited)==="one"?"приглашённый":"приглашённых"}</span></Show>
          </div>
        </>}
      </Show>
    </div>
    <div class="rowHead"><h2>{rows().length>1?"Дальше сегодня":desk().total?"Недавние встречи":"Перед первой встречей"}</h2>
      <Show when={desk().total || rows().length}>
        <Button class="subtle" disabled={desk().busy} onClick={connect}><Glyph name="calendar-check"/>Календарь Mac<Glyph name="chevron-right"/></Button>
      </Show>
    </div>
    <For each={rows().slice(1)} fallback={<>
      <For each={desk().items.slice(0,3)} fallback={<>
        <For each={[
          ["calendar-days","Календарь",desk().calendarReady?"Расписание из выбранных календарей Mac":"Встречи из Google, iCloud и других календарей Mac",desk().calendarReady?"Открыть":"Подключить",connect],
          ["audio-waveform","Расшифровка",desk().settings.speechReady?desk().settings.speechTitle:"Выберите модель распознавания речи",desk().settings.speechReady?"Настроить":"Выбрать модель",()=>p.options("Транскрипция")],
          ["file-pen-line","Итоги встречи",desk().settings.summaryReady?desk().settings.summaryTitle:"Выберите модель для конспектов и задач",desk().settings.summaryReady?"Настроить":"Выбрать модель",()=>p.options("Итоги встречи")]
        ]}>{([icon,title,hint,action,run])=>
          <Button class="event setupItem" disabled={desk().busy} onClick={run}>
            <span class="setupIcon"><Glyph name={icon}/></span>
            <span class="eventName">{title}<small>{hint}</small></span><span class="callTo">{action}</span>
            <Glyph name="chevron-right"/>
          </Button>}
        </For>
      </>}>{m=><Button class="event" onClick={()=>p.open(m.id)}><Glyph name="file-text"/><span class="eventName">{m.title}<small>{m.date} · {m.status}</small></span><Glyph name="chevron-right"/></Button>}</For>
    </>}>{m=>
      <Button class="event" disabled={desk().busy} onClick={()=>handle(m)}>
        <span class="eventTime">{m.start}<small>{m.end}</small></span><span class="stripe" style={{background:tone(m.calendar)}}/>
        <span class="eventName">{m.title}<small><Provider label={m.service}/> · <span class="cut">{m.calendar}</span></small></span>
        <span class="length">{m.min} мин</span><Glyph name="chevron-right"/>
      </Button>}
    </For>
    <Show when={review()}>{r=>
      <div class="promptCard">
        <span class="reviewSymbol"><Glyph name="file-pen-line"/></span>
        <div><b>{r().status==="draft"?"Проверить итоги встречи":"Поделиться итогами"}</b><small>{r().title}　·　{r().date}　·　{badge(r().status)}</small></div>
        <Button class="outline" onClick={()=>p.open(r().id)}><Glyph name="arrow-right"/>{r().status==="draft"?"Проверить":"Открыть"}</Button>
      </div>}
    </Show>
    <Show when={desk().total>3 && rows().length<2}>
      <Button class="subtle connect" onClick={()=>p.folder("")}>Все встречи<Glyph name="arrow-right"/></Button>
    </Show>
  </div>;
}
