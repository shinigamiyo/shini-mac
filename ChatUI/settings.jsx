import { createSignal, createMemo, createEffect, For, Show, onMount, onCleanup } from "solid-js";
import { Button } from "@kobalte/core/button";
import { ChoiceStrip, SearchField, Toggle } from "./controls";
import { Catalog } from "./catalog";
import { Glyph, desk, post, state } from "./bridge";

const prefs = () => desk().settings;
const sections = [
  ["Интерфейс", [
    ["Приложение", "palette", "тема светлая темная оформление разрешения звук доступ микрофон запись хранилище папка напоминания календарь автоматически", "Дополнительные настройки"],
    ["Островок", "audio-lines", "запись звонки экраны трекпад реплика", "Размер и расположение"],
    ["Боковая панель", "panel-right", "заметки слева справа скрывать", "Положение на экране"]
  ]],
  ["Обработка встреч", [
    ["Транскрипция", "audio-waveform", "речь текст распознавание язык модель whisper parakeet скачать", "Язык и проверка модели"],
    ["Голоса", "users", "спикеры участники собеседники разделение speakerkit fluidaudio pyannote whisperx время слов запомнить голос память знакомые голоса профили имена сравнение", "Модели и сохранённые голоса"],
    ["Итоги встречи", "sparkles", "стиль шаблон модель конспект резюме openai скачать qwen", "Стиль итогов и подключение"],
    ["Модели чата", "message-circle", "ии ответы порядок видимость openai скачать qwen gpt", "Установка и порядок моделей"],
    ["Словарь", "book-open", "имена правила слова замена термины", "Изменить словарь"]
  ]],
  ["Подключения", [
    ["Ключ OpenAI", "key-round", "api облако пароль связка", "Управлять ключом"],
    ["Расходы", "chart-no-axes-column", "openai затраты стоимость цена лимит", "Подробно по дням и моделям"],
    ["Агенты", "send", "отправка получатели экспорт", "Настроить получателей"]
  ]]
];
const nodes = sections.flatMap(([,items]) => items);
const routes = [
  ["Транскрипция","mic","speech"], ["Итоги встречи","sparkles","summary"], ["Модели чата","messages-square","chat"]
];
const island = [
  ["Показывать островок","island"], ["Показывать без записи","idle"],
  ["На других экранах","external"], ["Последняя реплика при наведении","showText"],
  ["Итоги после встречи","showResult"], ["Отклик трекпада","haptics"]
];
const dock = [
  ["Показывать во время встречи","dock"], ["Только в Shini","foregroundOnly"],
  ["Разместить слева","left"], ["Скрывать автоматически","autoHide"]
];

function NavigationRow(p) {
  return <Button class="nav" aria-current={p.active ? "page" : undefined} onClick={p.go}>
    <Glyph name={p.node[1]}/>{p.node[0]}
  </Button>;
}
function RowStyle(p) {
  return <Button class="rowStyle" disabled={p.disabled} onClick={p.go}>
    <span class="rowIcon"><Glyph name={p.icon}/></span>
    <span class="rowText">{p.name}<Show when={p.hint}><small>{p.hint}</small></Show></span>
    <Show when={p.warn}><span class="missing">Проверить</span></Show>
    <Glyph name={p.external ? "arrow-up-right" : "chevron-right"}/>
  </Button>;
}
function preview(index) {
  return <span aria-hidden="true" class={"mini skin" + index}>
    <span class="sketch"><span/><span/><span/><span/></span>
    <span class="sampleText"><b/><span/><span/><span/></span>
    <span class="activeTheme"><Glyph name="check"/></span>
  </span>;
}
function General(p) {
  return <>
    <h3>Оформление</h3>
    <ChoiceStrip class="themes" label="Оформление" items={["Светлая","Тёмная","Как на Mac"]}
      active={prefs().theme} choose={v => post("theme",v)} preview={preview}/>
    <h3>Обработка встреч</h3>
    <div class="rowGroup">
      <For each={routes}>{([name, icon, key]) =>
        <RowStyle icon={icon} name={name} hint={prefs()[key+"Title"]} warn={!prefs()[key+"Ready"] && prefs()[key+"Title"] !== "Выбрать модель"} go={() => p.go(name)}/>
      }</For>
    </div>
    <h3>Расписание и итоги</h3>
    <div class="rowGroup">
      <RowStyle name="Календари на Mac" hint="Включая подключённый Google Календарь" icon="calendar-days" go={()=>post("agenda")} external disabled={desk().busy}/>
      <Toggle label="Напомнить за две минуты" hint="В окне Shini перед встречей из календаря" checked={desk().reminders} change={()=>post("agendaReminders")}/>
      <Toggle label="Готовить итоги после записи" hint="При наличии установленных локальных моделей речи и текста. Без отправки в облако." checked={desk().autoReview} change={()=>post("autoLocalReview")} disabled={desk().busy}/>
    </div>
    <h3>Система</h3>
    <div class="rowGroup">
      <RowStyle name="Разрешения и проверка звука" icon="shield-check" go={() => post("access")} external disabled={desk().busy}/>
      <RowStyle name="Хранилище и папка записей" icon="hard-drive" go={p.more} external disabled={desk().busy}/>
    </div>
  </>;
}
function Switches(p) {
  return <div class="rowGroup">
    <For each={p.rows}>{([name,key],i) =>
      <Toggle label={name} checked={prefs()[key]} change={() => post("toggle",key)}
        disabled={desk().busy || (i()>0 && !prefs()[p.rows[0][1]])}/>
    }</For>
  </div>;
}
function Usage(){
  const [rows,set]=createSignal([]);
  const [period,choose]=createSignal("7 дней");
  onMount(()=>{window.usage=set;post("usage")});
  onCleanup(()=>{delete window.usage});
  const visible=()=>rows().filter(r=>r.days<parseInt(period()));
  function cost(items){
    if(!items.length) return "Нет данных";
    if(items.every(r=>r.count===r.unknown)) return "Нет цены";
    const total=items.reduce((sum,r)=>sum+r.cost,0);
    return total>0 && total<.0001?"< 0,0001 $":total.toLocaleString("ru-RU",{minimumFractionDigits:2,maximumFractionDigits:4})+" $";
  }
  return <>
    <ChoiceStrip label="Период" items={["7 дней","30 дней"]} active={period()} choose={choose}/>
    <h3>Оценка OpenAI · {cost(visible())}</h3>
    <div class="rowGroup">
      <For each={[...new Set(visible().map(r=>r.model))]}>{model=>
        <div class="statRow">{model}<b>{cost(visible().filter(r=>r.model===model))}</b></div>
      }</For>
    </div>
    <Show when={visible().some(r=>r.unknown)}><small>Запросы без известной цены не включены в сумму.</small></Show>
  </>;
}

function VoiceOptions() {
  const available = createMemo(() => (prefs().voiceEngines || []).filter(v => v.ready).map(v => v.title));
  const engine = () => prefs().voiceEngine || "SpeakerKit";
  return <>
    <div class="rowGroup">
      <div class="statRow voicePick">
        <span class="rowText">Разделение голосов<small>На этом Mac · только звук звонка</small></span>
        <Show when={available().length > 1} fallback={
          <b>{engine()}{prefs().voices ? "" : " · "+prefs().voiceSize}</b>
        }>
          <ChoiceStrip label="Модель разделения голосов" items={available()} active={engine()}
            choose={v => post("voiceEngine", v)} disabled={desk().busy}/>
        </Show>
      </div>
      <Show when={prefs().whisperX}>
        <div class="statRow"><span class="rowText">WhisperX<small>Уточняет время русских слов в записях Whisper</small></span>
          <span class="localReady"><Glyph name="check"/>Установлен</span>
        </div>
      </Show>
    </div>
    <p aria-live="polite">{!prefs().voices ? "Установите модель или выберите другую в списке моделей."
      : engine() === "FluidAudio" ? "FluidAudio использует pyannote Community-1. Для отдельной встречи можно выбрать SpeakerKit."
      : "SpeakerKit учитывает перебивания. Если два голоса звучат одновременно, Shini отметит спорные реплики."}</p>
  </>;
}

export function Settings(p) {
  const [query, search] = createSignal("");
  const normalize = s => s.trim().toLowerCase().replaceAll("ё","е");
  const matches = createMemo(() => nodes.filter(([name,,words,link]) =>
    normalize(query()).split(/\s+/).every(word => normalize([name,words,link].join(" ")).includes(word))));
  const node = () => nodes.find(item => item[0] === p.section);
  const route = () => routes.find(item => item[0] === p.section);
  let page;
  createEffect(() => { if (p.section) page?.scrollTo(0,0); });
  function go(label) {
    search(""); p.choose(label);
    queueMicrotask(() => {
      page?.querySelector("h1")?.focus({preventScroll:true});
      document.querySelector(".settingsNav [aria-current]")?.scrollIntoView({block:"nearest"});
    });
  }
  const more = () => post("configure", p.section);
  return <div class="settings">
    <div class="settingsNav" onKeyDown={e => {
      if(e.key==="Escape" && query()) { e.stopPropagation(); search(""); }
    }}>
      <Button class="back" onClick={p.close}><Glyph name="arrow-left"/>К встречам</Button>
      <div class="prefsSearch"><SearchField label="Поиск настроек" value={query()} change={search} hint="⌘F"
        accept={() => { if (query() && matches().length) go(matches()[0][0]); }}/></div>
      <nav aria-label="Настройки">
        <For each={sections}>{([label,items]) =>
          <Show when={items.some(item => matches().includes(item))}>
            <div class="groupName">{label}</div>
            <For each={items.filter(item => matches().includes(item))}>{item =>
              <NavigationRow node={item} active={p.section === item[0]} go={() => go(item[0])}/>
            }</For>
          </Show>
        }</For>
        <Show when={!matches().length}><div class="blank">Ничего не найдено</div></Show>
      </nav>
      <small>Shini {prefs().version}</small>
    </div>
    <div class="prefsPage" ref={page}>
      <div class="prefsInner">
        <h1 tabindex="-1">{p.section}</h1>
        <Show when={p.section === "Приложение"} fallback={<>
          <Show when={p.section === "Островок"}>
            <Switches rows={island}/>
            <h3>Звонки</h3><Switches rows={[["Предлагать запись звонков","suggest"]]}/>
          </Show>
          <Show when={p.section === "Боковая панель"}><Switches rows={dock}/></Show>
          <Show when={route()} keyed>{([label,icon,key]) => <>
            <div class="currentRoute"><Glyph name={icon}/>
              <div><small>{prefs()[key+"Ready"] ? "Сейчас выбрана" : "Требует проверки"}</small>
                <b>{prefs()[key+"Title"]}</b></div>
            </div>
            <Show when={key !== "speech" || prefs().speechAvailable} fallback={<p>Для локальной расшифровки нужен модуль распознавания речи.</p>}>
              <Catalog speech={key==="speech"} summary={key==="summary"} open={go}/>
            </Show>
          </>}</Show>
          <Show when={p.section === "Голоса"}>
            <VoiceOptions/>
            <h3>Как запомнить голос</h3>
            <div class="rowGroup">
              <For each={[
                ["audio-waveform","Разделите голоса","В меню встречи выберите «Голоса и текст» → «Уточнить голоса…». Включите сравнение с согласия участников."],
                ["users","Подпишите реплику","Проверьте голос на слух. Нажмите на подпись, укажите имя и отметьте «Запомнить голос»."],
                ["key-round","Проверьте имя на следующей встрече","При сравнении с той же моделью Shini предложит имя. Вы решаете, подходит ли оно."]
              ]}>{([icon,title,hint]) => <div class="statRow">
                <span class="rowIcon"><Glyph name={icon}/></span><span class="rowText">{title}<small>{hint}</small></span>
              </div>}</For>
            </div>
          </Show>
          <Show when={p.section === "Словарь"}>
            <p>Укажите, как писать имена, названия и термины, которые Shini слышит неправильно.</p>
            <div class="rowGroup"><For each={prefs().terms}>{pair=><div class="statRow">{pair[0]}<b>→ {pair[1]}</b></div>}</For></div>
          </Show>
          <Show when={p.section === "Ключ OpenAI"}>
            <p>Ключ нужен для платных запросов к OpenAI. Он хранится в Связке ключей macOS. Локальные модели работают без него.</p>
          </Show>
          <Show when={p.section === "Расходы"}><Usage/></Show>
          <Show when={p.section === "Агенты"}><p>Здесь можно выбрать получателей материалов встречи. Перед отправкой Shini покажет текст для проверки.</p></Show>
          <Button class={route() || ["Расходы","Островок","Боковая панель"].includes(p.section) ? "secondary" : "primary"}
            disabled={desk().busy} onClick={more}>{node()[3]}<Glyph name="arrow-up-right"/></Button>
        </>}>
          <General go={go} more={more}/>
        </Show>
      </div>
    </div>
  </div>;
}
