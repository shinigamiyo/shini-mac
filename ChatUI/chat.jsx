import studioCSS from "./studio/studio.css?inline";
import archiveCSS from "./studio/library.css?inline";
import { Glyph, state, update, post, desk, setDesk } from "./bridge";
import { Workspace, ModelButton } from "./workspace";
import filtersCSS from "./filters.css?inline";
import settingsCSS from "./settings.css?inline";
import workspaceCSS from "./workspace.css?inline";
import { batch, onMount, createSignal, For, Show } from "solid-js";
import { render } from "solid-js/web";
import { Button } from "@kobalte/core/button";
import { Collapsible } from "@kobalte/core/collapsible";
import { Accordion } from "@kobalte/core/accordion";
import { TextField } from "@kobalte/core/text-field";
import css from "./chat.css?inline";

function Sources(props) {
  return <Collapsible class="sources">
    <Collapsible.Trigger class="pill">
      <Glyph name="book-open"/>Источники <span>{props.rows.length}</span><Glyph name="chevron-down"/>
    </Collapsible.Trigger>
    <Collapsible.Content>
      <Accordion collapsible class="quotes">
        <For each={props.rows}>{row =>
          <Accordion.Item value={String(row.id)}>
            <Accordion.Header>
              <Accordion.Trigger class="row">
                <time>{row.time}</time><b>{row.speaker}</b>
                <span classList={{preview: !row.title}}>{row.title || row.text}</span><Glyph name="chevron-down"/>
              </Accordion.Trigger>
            </Accordion.Header>
            <Accordion.Content class="phrase">{row.text}
              <Show when={desk() && row.meeting && row.line}>
                <Button class="link" onClick={()=>post("openItem",row.meeting+"|"+row.line)}>
                  К реплике <Glyph name="arrow-up-right"/>
                </Button>
              </Show>
            </Accordion.Content>
          </Accordion.Item>
        }</For>
      </Accordion>
    </Collapsible.Content>
  </Collapsible>;
}

const [history, setHistory] = createSignal([]);
const [draft, write] = createSignal("");
function Answer(props) {
  return <div class="answer"><For each={props.runs}>{run =>
    <span class={run.style}>{run.text}</span>
  }</For></div>;
}

function Turn({item}) {
  const [copied, mark] = createSignal(false);
  return <article>
    <div class="question">{item.question}</div>
    <Answer runs={item.runs}/>
    <footer>
      <Show when={item.rows.length}><Sources rows={item.rows}/></Show>
      <div class="meta">
        <Button aria-label="Скопировать ответ" title="Скопировать ответ" onClick={() => {
          post("copy", item.id); mark(true); setTimeout(() => mark(false), 1500);
        }}><Glyph name={copied() ? "check" : "copy"}/></Button>
        <span title={item.model}>{item.model}</span>
        <Show when={item.partial}><small title="В запрос вошла часть реплик или истории">По выборке</small></Show>
      </div>
    </footer>
  </article>;
}

let input, log;
function edit(text) {
  write(text);
  post("draft", text);
}
function send() {
  if (state().enabled && draft().trim()) post("send", draft());
}
function Composer() {
  const label = () => state().pending ? "Остановить ответ" : state().cloud ? "Отправить в OpenAI" : "Отправить";
  return <div class="bottom">
    <Show when={state().error}><div role="alert">{state().error}</div></Show>
    <div class="composer">
      <TextField value={draft()} onChange={edit} readOnly={state().pending}>
        <TextField.TextArea ref={input} aria-label="Вопрос" placeholder="Задайте вопрос…" rows={1}
          autoResize submitOnEnter={false} onKeyDown={e => {
            if (e.key === "Enter" && !e.shiftKey && !e.isComposing) {
              e.preventDefault();
              if (!e.repeat) send();
            }
          }}/>
      </TextField>
      <div class="toolbar">
        <Show when={desk()} fallback={<Button class="model" disabled={state().locked} onClick={() => post("model")} title={state().model}>
          <Glyph name={state().cloud ? "cloud" : "cpu"}/><span>{state().model}</span><Glyph name="chevron-down"/>
        </Button>}><ModelButton/></Show>
        <Show when={state().count > 1800}><small>{state().count}/2000</small></Show>
        <Button class="action" aria-label={label()} title={label()}
          disabled={!state().pending && (!state().enabled || !draft().trim())}
          onClick={() => state().pending ? post("stop") : send()}>
          <Show when={state().pending} fallback={<Glyph name="arrow-up"/>}><div class="stop"/></Show>
        </Button>
      </div>
    </div>
    <Show when={state().cloud}><div class="notice">Платный API OpenAI · Вопрос, история и реплики без аудио и личных заметок</div></Show>
  </div>;
}

function Chat() {
  onMount(()=>log.querySelector("article:last-of-type")?.scrollIntoView());
  return <>
    <main ref={log}>
      <Show when={!history().length && !state().pending}>
        <section>
          <h2>{state().empty ? "Пока нет расшифровки" : state().project ? "Спросите о проекте" : "Что хотите уточнить?"}</h2>
          <Show when={!state().empty} fallback="Выберите встречу с готовым текстом.">
            <For each={state().project ? ["Что изменилось от встречи к встрече?", "Какие вопросы ещё не закрыты?", "Кто что обещал и к какому сроку?"] :
                ["О чём договорились?", "Что нужно сделать и кто отвечает?", "Какие риски обсуждали?"]}>{text =>
              <Button onClick={() => { edit(text); input.focus(); }}><Glyph name="corner-down-right"/>{text}</Button>
            }</For>
          </Show>
        </section>
      </Show>
      <For each={history()}>{item => <Turn item={item}/>}</For>
      <Show when={state().pending}>
        <article>
          <div class="question">{draft()}</div>
          <Show when={state().preview.length} fallback={<div role="status">Ищу ответ в репликах…</div>}>
            <Answer runs={state().preview}/>
          </Show>
        </article>
      </Show>
    </main>
    <Composer/>
  </>;
}

document.head.appendChild(document.createElement("style")).textContent = css + workspaceCSS + settingsCSS + filtersCSS + studioCSS + archiveCSS;
render(() => <Show when={state().scope}>
  <Show when={desk()} fallback={<Chat/>}><Workspace chat={Chat}/></Show>
</Show>, document.body);
window.present = next => {
  const old = state();
  const changed = old.scope !== next.scope;
  const nearEnd = log && log.scrollHeight - log.clientHeight - log.scrollTop < 48;
  const follow = (next.pending && (!old.pending || nearEnd)) || (old.pending && nearEnd);
  document.body.classList.toggle("dark", next.dark);
  // Acknowledge native resets only. An older echo must never replace a newer keystroke.
  if (changed || (old.pending && !next.pending)) write(next.draft);
  // A new document and its chat scope must arrive in one render.
  batch(() => {
    update(next);
    if (next.workspace) setDesk(next.workspace);
    if (next.history) setHistory(next.history);
  });
  if (!log?.isConnected) return;
  if (follow)
    log.scrollTop = log.scrollHeight;
  else if (changed || (next.history && !old.pending && !next.pending))
    log.querySelector("article:last-of-type")?.scrollIntoView();
};
post("ready");
