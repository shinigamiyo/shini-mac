import { createSignal, createMemo, For, Show } from "solid-js";
import { Button } from "@kobalte/core/button";
import { ChoiceStrip, Menu, SearchField, Toggle } from "./controls";
import { desk, state, post, Glyph } from "./bridge";

const prefs = () => desk().settings;
const price = n => n.toLocaleString("ru-RU", {maximumFractionDigits: 4}) + " $";

function detail(model) {
  if (model.cloud) {
    return model.rate ? "≈ " + price(model.rate[0]) + " вход · " + price(model.rate[1]) + " выход за 1 млн токенов"
      : "Платно · цена неизвестна";
  }
  if (model.repair) return model.size + " · Нужна проверка";
  if (!model.size) return model.detail;
  return [model.size, model.ready ? (model.shared ? "Уже на Mac" : "Установлена") : "Для загрузки", model.detail]
    .filter(Boolean).join(" · ");
}

export function Catalog(p) {
  const [query, search] = createSignal("");
  const [organize, manage] = createSignal(false);
  const current = () => p.summary ? prefs().summary : prefs().current;
  const [cloud, provider] = createSignal(!p.speech && current().startsWith("api:"));
  const choices = createMemo(() => p.speech ? prefs().speech : prefs().models.filter(m =>
    m.cloud === cloud() && (!p.close || m.visible)));
  // Index by persistent ID so a Swift state refresh cannot drop focus from a switch.
  const ids = createMemo(() => choices()
    .filter(m => [m.title, m.name, m.id, m.detail].join(" ").toLowerCase().includes(query().trim().toLowerCase()))
    .map(m => m.id));
  const purpose = () => p.speech ? "Транскрипция" : p.summary ? "Итоги встречи" : "Модели чата";
  function select(m) {
    if (m.repair) post("configure", purpose());
    else post(p.speech ? "speechModel" : p.summary ? "summaryModel" : "chatModel", m.id);
    p.close?.();
  }

  return <div class="catalog">
    <Show when={!p.speech}>
      <div class="catalogHead">
        <ChoiceStrip label="Обработка" items={["На Mac","OpenAI"]} active={cloud() ? "OpenAI" : "На Mac"}
          choose={v => { provider(v === "OpenAI"); search(""); }}/>
        <Show when={!p.close && !p.summary}>
          <Button class="link" aria-pressed={organize()} onClick={() => manage(!organize())}>
            <Glyph name={organize() ? "check" : "sliders-horizontal"}/>{organize() ? "Готово" : "Видимость в чате"}
          </Button>
        </Show>
      </div>
    </Show>
    <Show when={organize()}>
      <small>Выберите, какие модели показывать в меню чата. Изменения сохраняются сразу.</small>
    </Show>
    <Show when={cloud() && !organize()}>
      <div class="cloudInfo"><Glyph name="cloud"/><small>Платный API OpenAI. При запросе текст уйдёт в OpenAI. Цены ориентировочные.</small>
        <Show when={!p.close}><Button class="link" onClick={() => p.open("Ключ OpenAI")}>Ключ</Button></Show>
      </div>
    </Show>
    <Show when={choices().length > 3 || query()}>
      <SearchField label="Найти модель" value={query()} change={search}/>
    </Show>
    <div class="modelRows">
      <For each={ids()} fallback={<div class="blank">{query() ? "Модель не найдена" :
        p.close ? "Нет видимых моделей. Проверьте другой раздел или настройте список." :
        "Нет доступных моделей. Проверьте подключение в параметрах ниже."}</div>}>{id => {
        const row = () => choices().find(m => m.id === id);
        const title = () => row().title || row().name;
        const chosen = () => p.speech ? row().active : current() === id;
        const ready = () => chosen() && row().ready;
        return <Show when={row()}>
          <Show when={organize()} fallback={
            <div class="modelPick" classList={{selectedModel:ready()}}>
              <span class="modelInfo"><b>{title()}</b><small>{detail(row())}</small></span>
              <Show when={!ready()} fallback={<span class="selectAction"><Glyph name="check"/>Выбрана</span>}>
                <Button class="selectAction" disabled={state().locked}
                  aria-label={(row().repair ? "Проверить " : row().ready ? "Выбрать " : "Скачать и выбрать ") + title()}
                  onClick={() => select(row())}>
                  {row().repair ? "Проверить" : row().ready ? "Выбрать" : "Скачать и выбрать"}
                </Button>
              </Show>
            </div>}>
            <Toggle label={title()} checked={row().visible} disabled={state().locked} change={() => post("visibility",id)}/>
          </Show>
        </Show>;
      }}</For>
    </div>
    <Show when={!organize() && !p.summary && cloud() && prefs().current === prefs().standard}>
      <Menu label="Уровень рассуждения" title={"Рассуждение · " + prefs().effort}
        items={prefs().levels.map(v => [v, () => post("effort", v), state().locked, v === prefs().effort ? "check" : null])}/>
    </Show>
  </div>;
}
