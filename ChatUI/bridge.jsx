import {createSignal} from "solid-js";
const icons = import.meta.glob("../Sources/Shini/Lucide/*.svg",
  { eager: true, query: "?raw", import: "default" });
// Only local Lucide assets can reach innerHTML. All user content is text.
export function Glyph(props) {
  return <i aria-hidden="true" innerHTML={icons["../Sources/Shini/Lucide/" + props.name + ".svg"]}/>;
}

export const [state, update] = createSignal({});
export const post = (action, value = "") =>
  window.webkit.messageHandlers.chat.postMessage({ action, value, scope: state().scope });

export const [desk, setDesk] = createSignal();
