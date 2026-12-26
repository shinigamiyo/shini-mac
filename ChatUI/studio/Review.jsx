import { For, Show, createSignal, createEffect, onMount, onCleanup } from "solid-js";
import { Button } from "@kobalte/core/button";
import { Glyph, desk, post } from "../bridge";
import { IconButton, ChoiceStrip } from "../controls";
import { badge, pending } from "./Day";

const page=()=>desk().page;
const review=()=>desk().team.review;
const postReview=action=>post(action,review().id);

function Modal(p) {
  let dialog;
  onMount(()=>dialog.showModal());
  onCleanup(()=>dialog.close());
  return <dialog class="studioSheet" ref={dialog} onCancel={p.close} aria-label={p.title}>
    <div class="sheetHead"><h2>{p.title}</h2><IconButton label="Закрыть" icon="x" onClick={p.close}/></div>
    {p.children}
  </dialog>;
}
function MinutesEditor(p) {
  const snapshot = page();
  const [abstract,write] = createSignal(snapshot.overview);
  const [questions,ask] = createSignal(snapshot.questions.join("\n"));
  const stale = () => desk().busy || snapshot.id!==page().id || snapshot.overview!==page().overview;
  function save(e) {
    e.preventDefault();
    if(stale() || !abstract().trim())return;
    post("teamMinutes",JSON.stringify({meeting:snapshot.id,overview:abstract().trim(),
      questions:questions().split("\n").map(q=>q.trim()).filter(Boolean)}));
    p.close();
  }
  return <Modal title="Изменить итоги" close={p.close}>
    <form onSubmit={save}>
      <label>Краткое содержание<textarea required rows="5" maxLength={24000} value={abstract()} onInput={e=>write(e.currentTarget.value)}/></label>
      <label>Открытые вопросы, по одному в строке<textarea rows="3" maxLength={12000} value={questions()} onInput={e=>ask(e.currentTarget.value)}/></label>
      <p class="helper">Изменения вернут итоги на проверку. Расшифровка и личные заметки сохранятся.</p>
      <div class="barActions"><Button class="outline" type="button" onClick={p.close}>Отмена</Button>
        <button class="primary" type="submit" disabled={stale() || !abstract().trim()}>Сохранить</button>
      </div>
    </form>
  </Modal>;
}
function Editor(p) {
  const item=p.item;
  const [text,setText]=createSignal(item.text);
  const [owner,setOwner]=createSignal(item.owner);
  const [due,setDue]=createSignal(item.due);
  function save(e) {
    e.preventDefault();
    if(!text().trim() || desk().busy)return;
    post("teamEdit",JSON.stringify({id:item.id,meeting:item.meeting||review().id,text:text(),owner:owner(),due:due()}));
    p.close();
  }
  return <Modal title="Изменить задачу" close={p.close}>
    <form onSubmit={save}>
      <label>Задача<textarea required maxLength={4000} rows="3" value={text()} onInput={e=>setText(e.currentTarget.value)}/></label>
      <label>Кто отвечает<input maxLength={160} value={owner()} onInput={e=>setOwner(e.currentTarget.value)}/></label>
      <label>Срок<input maxLength={160} value={due()} onInput={e=>setDue(e.currentTarget.value)}/></label>
      <Show when={!item.draft}><p class="helper">Изменения подтверждённой задачи попадут на повторную проверку.</p></Show>
      <div class="barActions"><Button class="outline" type="button" onClick={p.close}>Отмена</Button>
        <button class="primary" type="submit" disabled={!text().trim()||desk().busy}>{item.draft?"Сохранить":"Проверить изменения"}</button></div>
    </form>
  </Modal>;
}
function Handoff(p) {
  const [copied,mark]=createSignal(false);
  return <Modal title="Текст для команды" close={p.close}>
    <div class="sharedText">{review().teamText}</div>
    <p class="helper">Личные заметки и расшифровка останутся на этом Mac. Вставьте текст в рабочий чат и отправьте его сами.</p>
    <div class="barActions">
      <Show when={review().status!=="sent"}>
        <Button class="subtle" disabled={desk().busy} onClick={()=>{postReview("teamLater");p.close()}}>Через 15 мин</Button>
      </Show>
      <Button class={review().status==="copied"?"outline":"primary"} disabled={desk().busy}
        onClick={()=>{postReview("teamCopy");mark(true)}}><Glyph name="copy"/>{copied() && review().status==="copied"?"Скопировано":"Скопировать"}</Button>
      <Show when={review().status==="copied"}>
        <Button class="primary" disabled={desk().busy} onClick={()=>{postReview("teamSent");p.close()}}><Glyph name="check"/>Я отправил</Button>
      </Show>
    </div>
  </Modal>;
}
function Stamp(p) {
  return <Show when={p.item?.time && (p.item.line||p.item.id)}>
    <Button class="jump" title="Показать реплику" onClick={()=>p.reveal(p.item.line||p.item.id)}>{p.item.time}</Button>
  </Show>;
}
function TaskRow(p) {
  const item = p.item;
  const locked = () => item.draft || item.blocked || desk().incomplete;
  const change=()=>post("teamDone",JSON.stringify({meeting:item.meeting||review().id,id:item.id,done:!item.done}));
  return <div class="taskLine" classList={{finished:item.done}}>
    <Button class="checkTask" role="checkbox" aria-checked={!!item.done} title={locked()?"Сначала подтвердите итоги":item.done?"Вернуть в работу":"Готово"}
      aria-label={"Отметить задачу «"+item.text+"»"} disabled={locked()||desk().busy} onClick={change}>
      <span><Show when={item.done}><Glyph name="check"/></Show></span>
    </Button>
    <div class="taskText"><span>{item.text}</span>
      <Show when={item.meeting}><Button class="contextLink" onClick={()=>p.open(item.meeting)}>{item.title}{item.draft?" · Черновик":""}</Button></Show>
    </div>
    <div class="taskOwner" title={item.owner}>
      {item.owner||"Не назначено"}
    </div>
    <div class="taskDue">{item.due||"Без срока"}</div>
    <IconButton label="Изменить задачу" icon="pencil" onClick={()=>p.edit(item)} disabled={desk().busy||item.blocked||desk().incomplete}/>
    <Stamp reveal={line=>item.meeting?p.open(item.meeting,line):p.reveal(line)} item={item}/>
  </div>;
}
export function Recap(p) {
  const [editor,edit]=createSignal();
  const [share,setShare]=createSignal(false);
  const [editingMinutes,setEditingMinutes]=createSignal(false);
  const [confirming,confirm]=createSignal("");
  const points=()=>review().items.filter(item=>item.kind==="agreement");
  const lead=()=>points().find(item=>item.text===page().overview);
  const other=()=>points().filter(item=>item!==lead());
  const tasks=()=>review().items.filter(item=>item.kind==="task");
  createEffect(()=>{
    if(confirming() && confirming()===review().id && review().status==="confirmed"){
      confirm("");setShare(true);
    }
  });
  return <>
    <div class="scroll recap">
      <div class="sectionLabel"><h2>{lead()?"Что решили":"Коротко"}</h2><Stamp item={lead()} reveal={p.reveal}/>
        <IconButton icon="pencil" label="Изменить итоги" disabled={desk().busy||desk().incomplete} onClick={()=>setEditingMinutes(true)}/>
        <Show when={review().items.some(d=>d.draft)}>
          <Button class="subtle checkItems" onClick={()=>post("decisions")} disabled={desk().busy}><Glyph name="list-checks"/>Проверить пункты</Button>
        </Show>
      </div>
      <p class="abstract">{page().overview}</p>
      <Show when={other().length}>
        <Show when={!lead()}><h2>Что решили</h2></Show>
        <For each={other()}>{d=><div class="decisionRow"><p>{d.text}</p><Stamp item={d} reveal={p.reveal}/></div>}</For>
      </Show>
      <Show when={tasks().length}>
        <div class="sectionLabel"><h2>Задачи</h2><small>К реплике</small></div>
        <For each={tasks()}>{d=><TaskRow item={d} edit={edit} reveal={p.reveal}/>}</For>
      </Show>
      <Show when={page().questions.length}>
        <div class="sectionLabel"><h2>{page().questions.length===1?"Открытый вопрос":"Открытые вопросы"}</h2></div>
        <For each={page().questions}>{q=><div class="decisionRow"><p>{q}</p>
          <Stamp item={page().lines.find(l=>l.text===q)} reveal={p.reveal}/>
        </div>}</For>
      </Show>
      <Show when={page().topics.length || page().chapters.length}>
        <details><summary>Ход встречи</summary>
          <For each={page().topics}>{t=><><h3>{t.title}</h3><p>{t.text}</p></>}</For>
          <For each={page().chapters}>{ch=><div class="decisionRow"><p>{ch.text}</p><Stamp item={ch} reveal={p.reveal}/></div>}</For>
        </details>
      </Show>
    </div>
    <div class="reviewEnd">
      <Glyph name="shield-check"/>
      <span>{review().issue || (review().status==="draft"?"ИИ может ошибаться. Сверьте итоги с записью.":review().status==="sent"?"Вы отметили итоги как отправленные.":review().remindAt?"Напомню в "+new Date(review().remindAt).toLocaleTimeString("ru-RU",{hour:"2-digit",minute:"2-digit"}):"Итоги проверены. Отправка вручную.")}</span>
      <Show when={review().issue} fallback={<>
        <Show when={review().status==="draft"} fallback={<Button class="primary" disabled={desk().busy} onClick={()=>setShare(true)}><Glyph name="copy"/>Текст для команды</Button>}>
          <Button class="primary" disabled={desk().busy} onClick={()=>{confirm(review().id);postReview("teamConfirm")}}><Glyph name="check"/>Подтвердить итоги</Button>
        </Show>
      </>}>
        <Button class="outline" disabled={desk().busy} onClick={()=>post(page().step?"next":"decisions")}>{page().step||"Проверить версии"}</Button>
      </Show>
    </div>
    <Show when={editor()}>{m=><Editor item={m()} close={()=>edit()}/>}</Show>
    <Show when={editingMinutes()}><MinutesEditor close={()=>setEditingMinutes(false)}/></Show>
    <Show when={share() && review().teamText}><Handoff close={()=>setShare(false)}/></Show>
  </>;
}
export function Queue(p) {
  const [mode,choose]=createSignal("Все");
  const [editor,edit]=createSignal();
  const [query,change]=createSignal("");
  const tasks=()=>desk().team.tasks.filter(t=>
    (mode()==="Все" || (mode()==="Мои" && t.mine) || (mode()==="В работе" && !t.done) || (mode()==="Готово" && t.done))
      && [t.project,t.text,t.owner,t.title,t.due].join(" ").toLowerCase().includes(query().toLowerCase().trim()));
  return <div class="today queue">
    <Show when={p.tasks} fallback={<>
      <h1>На проверку</h1><p class="helper">Проверьте договорённости и подготовьте сообщение. Отправку отмечаете вы.</p>
      <For each={pending()} fallback={<div class="emptyState"><Glyph name="circle-check"/>Всё проверено</div>}>
        {r=><Button class="event" onClick={()=>p.open(r.id)}>
          <span class="reviewSymbol"><Glyph name="file-pen-line"/></span>
          <span class="eventName">{r.title}<small>{r.date} · {r.project}</small></span>
          <span class="pill">{r.remindAt>Date.now()?"До "+new Date(r.remindAt).toLocaleTimeString("ru-RU",{hour:"2-digit",minute:"2-digit"}):badge(r.status)}</span>
          <Glyph name="chevron-right"/>
        </Button>}
      </For>
    </>}>
      <div class="dayHeading"><h1>Задачи</h1><Button class="outline" onClick={()=>post("commitments")}>Мои обещания<Glyph name="arrow-up-right"/></Button></div>
      <p class="helper">Откройте время справа, чтобы сверить поручение с разговором. Отмечать выполнение можно после подтверждения итогов.</p>
      <div class="queueTools"><ChoiceStrip items={["Все","Мои","В работе","Готово"]} active={mode()} label="Состояние задачи" choose={choose}/>
        <input placeholder="Задача, проект или имя" aria-label="Найти задачу" value={query()} onInput={e=>change(e.currentTarget.value)}/>
      </div>
      <For each={tasks()} fallback={<div class="emptyState"><Glyph name="list-checks"/>Нет подходящих задач</div>}>
        {item=><TaskRow item={item} edit={edit} open={p.open}/>}
      </For>
      <Show when={editor()}>{m=><Editor item={m()} close={()=>edit()}/>}</Show>
    </Show>
  </div>;
}
