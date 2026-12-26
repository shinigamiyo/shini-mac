import { createSignal, For, Show } from "solid-js";
import { Button } from "@kobalte/core/button";
import { DropdownMenu } from "@kobalte/core/dropdown-menu";
import { SegmentedControl } from "@kobalte/core/segmented-control";
import { Switch } from "@kobalte/core/switch";
import { TextField } from "@kobalte/core/text-field";
import { Glyph } from "./bridge";

export function IconButton(p) {
  return <Button class={"icon " + (p.class || "")} title={p.label} aria-label={p.label}
    disabled={p.disabled} onClick={p.onClick}><Glyph name={p.icon}/></Button>;
}

export function ChoiceStrip(p) {
  return <SegmentedControl class={"strip " + (p.class || "")} aria-label={p.label}
    value={p.active} onChange={p.choose} disabled={p.disabled}>
    <For each={p.items}>{(item, index) =>
      <SegmentedControl.Item value={item}>
        <SegmentedControl.ItemInput/>
        <SegmentedControl.ItemLabel>{p.preview?.(index())}<span>{item}</span></SegmentedControl.ItemLabel>
      </SegmentedControl.Item>
    }</For>
  </SegmentedControl>;
}

export function Menu(p) {
  // VoiceOver activation and the row's context menu send a click without pointerdown.
  const [opened, setOpened] = createSignal(false);
  const [section, setSection] = createSignal("");
  const group = () => section() && p.items.find(row => row?.group === section());
  let content;
  // Kobalte dispatches onSelect on pointer-up and key-down. WebKit also
  // supports click-only accessibility activation. Consume either route once.
  let activated = false;
  function showMenu(next) {
    if (next && !opened()) { activated = false; setSection(""); }
    setOpened(next);
  }
  function activate(select, disabled, clickOnly = false) {
    if (disabled || activated || !opened()) return;
    activated = true;
    if (clickOnly) showMenu(false);
    select();
  }
  function entry([label, select, disabled, icon, danger]) {
    return <DropdownMenu.Item class="option" classList={{danger}} disabled={!!disabled} textValue={label}
      onSelect={() => activate(select, disabled)}
      onClick={e => { if (!e.detail) activate(select, disabled, true); }}>
      <Show when={icon}><Glyph name={icon}/></Show>{label}
    </DropdownMenu.Item>;
  }
  // Replace the rows in place so a diagonal pointer move can never open
  // a neighbouring group on the way to a command.
  function visit(next) {
    if (!opened() || activated || section()===next) return;
    const previous = section();
    setSection(next);
    queueMicrotask(()=>{
      if (!opened() || !content?.isConnected) return;
      const rows = [...content.querySelectorAll(".option:not([data-disabled])")];
      const focus = next ? rows[1] : rows.find(row=>row.dataset.section===previous);
      (focus || rows[0])?.focus();
    });
  }
  function row(item) {
    if (!item.group) return entry(item);
    const enter = ()=>visit(item.group);
    return <DropdownMenu.Item class="option subgroup" textValue={item.group} data-section={item.group}
      closeOnSelect={false} onSelect={enter} onClick={e=>{ if (!e.detail) enter(); }}
      onKeyDown={e=>{if(e.key==="ArrowRight"){e.preventDefault();enter()}}}>
      <Glyph name={item.icon}/>{item.group}<Glyph name="chevron-right"/>
    </DropdownMenu.Item>;
  }
  return <DropdownMenu open={opened()} onOpenChange={showMenu} placement="bottom-end" gutter={5} modal={false}>
    <DropdownMenu.Trigger disabled={p.disabled} onClick={e => {
      if (p.disabled) return;
      if (!e.detail && e.currentTarget.dataset.pointerType !== "touch") showMenu(!opened());
    }} class={"menuKey " + (p.class || "")} title={p.label} aria-label={p.label}>
      <Show when={p.title}><span>{p.title}</span></Show><Glyph name={p.title ? "chevron-down" : "ellipsis"}/>
    </DropdownMenu.Trigger>
    <DropdownMenu.Portal>
      <DropdownMenu.Content ref={content} class="surface menu" classList={{grouped:!!p.grouped}}
        aria-label={section() || p.label}
        onKeyDown={e=>{if(section() && e.key==="ArrowLeft"){e.preventDefault();visit("")}}}>
        <Show when={group()} fallback={<For each={p.items.filter(Boolean)}>{row}</For>}>
          {current=><>
            <DropdownMenu.Item class="option menuBack" textValue="Назад" aria-label={"Назад · "+section()}
              closeOnSelect={false} onSelect={()=>visit("")} onClick={e=>{if(!e.detail) visit("")}}>
              <Glyph name="arrow-left"/>{section()}
            </DropdownMenu.Item>
            <For each={current().items.filter(Boolean)}>{entry}</For>
          </>}
        </Show>
      </DropdownMenu.Content>
    </DropdownMenu.Portal>
  </DropdownMenu>;
}

export function SearchField(p) {
  let input;
  function clear() { p.change(""); input.focus(); }
  return <TextField class="search" value={p.value} onChange={p.change}>
    <Glyph name="search"/>
    <TextField.Input ref={el => { input = el; p.inputRef?.(el); }} placeholder={p.label} aria-label={p.label}
      onKeyDown={e => {
        if (e.key === "Escape" && p.value) { e.preventDefault(); e.stopPropagation(); clear(); }
        else if (e.key === "Enter" && !e.isComposing) p.accept?.();
      }}/>
    <Show when={p.value} fallback={p.hint && <kbd>{p.hint}</kbd>}>
      <IconButton label="Очистить поиск" icon="x" onClick={clear}/>
    </Show>
  </TextField>;
}

export function Toggle(p) {
  return <Switch class="toggle" checked={p.checked} disabled={p.disabled} onChange={p.change}>
    <Switch.Label>{p.label}<Show when={p.hint}><small>{p.hint}</small></Show></Switch.Label>
    <Switch.Input/><Switch.Control class="trackSwitch"><Switch.Thumb/></Switch.Control>
  </Switch>;
}
