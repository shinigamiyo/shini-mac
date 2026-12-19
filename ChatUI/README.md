# Saved meetings workspace

Use Node 22.12+ and npm. From this directory run `npm ci --ignore-scripts` then
`npm run build`. Commit the generated Web/chat.js and Web/chat-licenses.md together
with the inputs. Shini packages these resources directly and needs no Node runtime.

The local WebKit view receives presentation data via callAsyncJavaScript, not HTML.
Keep all user and model text in text nodes. Only bundled Lucide icons are markup.
The bridge accepts draft, send, stop, model and copy actions for the current scope.
Swift validates each send and owns preferences, storage and network access.

workspace.jsx shares one offline view with chat.jsx. WorkspaceDocument exposes
the visible index, current page and settings labels. Route new commands through
WorkspaceActions and resolve identifiers in Swift before opening native sheets.
Keep recording controls, keys and outbound confirmations native.
