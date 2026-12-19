import { createSignal, createMemo, For, Show } from "solid-js";
import { Button } from "@kobalte/core/button";
import { Popover } from "@kobalte/core/popover";
import { ChoiceStrip, IconButton, SearchField } from "./controls";
import { Glyph, desk, post } from "./bridge";

const modes = ["Фильтр эха", "Только звонок", "Обе дорожки"];
const explanations = [
  "Скрываем повторы с микрофона.",
  "Без реплик с вашего микрофона.",
  "Показываем все реплики, включая повторы."
];
const colors = ["#5375ef","#19a692","#e69638","#a276d9","#da6186"];
export const speakerColor = index => colors[index % colors.length];

// Keep arrow navigation within the short list. Leave normal Tab navigation
// to the popover and text-editing keys to its search field.
function ChoiceList(p) {
  const [query, search] = createSignal("");
  const filtered = createMemo(()=>{
    const text = query().trim().toLowerCase();
    if (text) return p.items.filter(([,name])=>name.toLowerCase().includes(text));
    if (p.items.length<=6 || !p.active) return p.items;
    const selected = p.items.find(([key])=>key===p.active);
    return selected ? [selected,...p.items.filter(row=>row!==selected)] : p.items;
  });
  const chooseFirst = ()=>{ if (query().trim() && filtered().length) p.choose(filtered()[0][0]); };
  function move(e) {
    if (e.isComposing || !["ArrowDown","ArrowUp"].includes(e.key)) return;
    const buttons = [...e.currentTarget.querySelectorAll(".choices button")];
    const index = buttons.indexOf(e.target);
    if (!buttons.length) return;
    e.preventDefault();
    const next = index<0 ? (query().trim()?0:1) : index + (e.key==="ArrowDown"?1:-1);
    buttons[Math.max(0,Math.min(next,buttons.length-1))].focus();
  }
  return <div class="filterList" onKeyDown={move}>
    <Show when={p.items.length>6}>
      <SearchField label={p.searchLabel} value={query()} change={search} accept={chooseFirst}/>
    </Show>
    <div class="choices" role="group" aria-label={p.label}>
      <Show when={!query().trim()}>
        <Button aria-pressed={!p.active} onClick={()=>p.choose("")}>
          <Glyph name={p.icon}/><span>{p.all}</span><Show when={!p.active}><Glyph name="check"/></Show>
        </Button>
      </Show>
      <For each={filtered()}>{row=>
        <Button aria-pressed={p.active===row[0]} onClick={()=>p.choose(row[0])}>
          <Show when={p.colors} fallback={<Glyph name="folder"/>}>
            <span class="swatch" aria-hidden="true" style={{background:speakerColor(p.items.indexOf(row))}}/>
          </Show>
          <span>{row[1]}</span><Show when={p.active===row[0]}><Glyph name="check"/></Show>
        </Button>
      }</For>
      <Show when={!filtered().length}><small role="status">Совпадений нет</small></Show>
    </div>
  </div>;
}

export function Projects() {
  const [open, change] = createSignal(false);
  const projects = createMemo(()=>desk().projects.filter(Boolean).map(name=>[name,name]));
  return <Popover open={open()} onOpenChange={change} placement="bottom-start" gutter={6}>
    <Popover.Trigger class="icon projectKey" classList={{chosen:!!desk().project}} title="Проекты" aria-label="Проекты">
      <Glyph name="folder"/>
    </Popover.Trigger>
    <Popover.Portal><Popover.Content class="surface filters projects">
      <Popover.Title>Проекты</Popover.Title>
      <ChoiceList label="Проекты" all="Все проекты" icon="folder" searchLabel="Найти проект" items={projects()}
        active={desk().project} choose={value=>{change(false);post("folder",value)}}/>
    </Popover.Content></Popover.Portal>
  </Popover>;
}

export function TranscriptFilters(p) {
  const [open, change] = createSignal(false);
  const page = ()=>desk().page;
  const mode = ()=>page().reading;
  const selected = ()=>p.people.find(([key])=>key===p.person)?.[1];
  const summary = ()=>[mode()!==modes[0] && mode(),selected()].filter(Boolean).join(" · ");
  function reset() {
    p.choose("");
    if (mode()!==modes[0]) post("reading",modes[0]);
    change(false);
  }
  return <div class="filterControl" classList={{active:!!summary()}}>
    <Popover open={open()} onOpenChange={change} placement="bottom-start" gutter={6}>
      <Popover.Trigger title={summary() || "Фильтры транскрипции"}
        aria-label={summary() ? "Фильтры · "+summary() : "Фильтры"}>
        <Glyph name="sliders-horizontal"/><span>{summary() || "Фильтры"}</span>
      </Popover.Trigger>
      <Popover.Portal><Popover.Content class="surface filters">
        <div class="filterHeading">
          <Popover.Title>{page().both?"Дорожки":"Участники"}</Popover.Title>
          <Show when={summary()}><Button class="link" onClick={reset}>Сбросить</Button></Show>
        </div>
        <Show when={page().both}>
          <ChoiceStrip items={modes} label="Дорожки" active={mode()} choose={value=>post("reading",value)}/>
          <p aria-live="polite">{explanations[modes.indexOf(mode())]}</p>
        </Show>
        <Show when={p.people.length>1 || p.person}>
          <Show when={page().both}><div class="filterCaption">Участники</div></Show>
          <ChoiceList colors label="Участники" all="Все участники" icon="users" searchLabel="Найти участника"
            active={p.person} items={p.people} choose={key=>{p.choose(key);change(false)}}/>
        </Show>
      </Popover.Content></Popover.Portal>
    </Popover>
    <Show when={summary()}><IconButton icon="x" label="Сбросить фильтры" onClick={reset}/></Show>
  </div>;
}
