// Talks to the game inside the app's web view through Chrome's DevTools protocol. Only test copies of the app
// (debug builds) allow this. Needs Node 22 (built-in fetch and WebSocket).
//   node cdp.mjs <port> eval '<js>'     run a line of JavaScript in the page and print the result
//   node cdp.mjs <port> crash           stop the page's process, as if the phone had run short of memory
const [, , port, cmd, arg] = process.argv;
const wait = ms => new Promise(r => setTimeout(r, ms));

async function connect() {
  const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
  const t = list.find(x => x.type === 'page' && /index\.html/.test(x.url)) || list.find(x => x.type === 'page');
  if (!t) throw new Error('no page: ' + JSON.stringify(list).slice(0, 300));
  const ws = new WebSocket(t.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = () => rej(new Error('websocket failed')); });
  let id = 0; const waiting = new Map();
  ws.onmessage = ev => { const m = JSON.parse(ev.data); if (m.id && waiting.has(m.id)) { waiting.get(m.id)(m); waiting.delete(m.id); } };
  const send = (method, params = {}, ms = 20000) => new Promise((res, rej) => {
    const i = ++id; waiting.set(i, res); ws.send(JSON.stringify({ id: i, method, params }));
    setTimeout(() => { if (waiting.has(i)) { waiting.delete(i); rej(new Error('TIMEOUT ' + method)); } }, ms);
  });
  const ev = async (expr, ms) => {
    const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true }, ms);
    if (r.error) return 'ERROR ' + JSON.stringify(r.error);
    if (r.result.exceptionDetails) return 'EXCEPTION ' + JSON.stringify(r.result.exceptionDetails).slice(0, 300);
    return r.result.result.value;
  };
  return { ws, send, ev, url: t.url };
}

const c = await connect();
const { send, ev } = c;

if (cmd === 'eval') {
  console.log(await ev(arg, 20000));
} else if (cmd === 'crash') {
  send('Page.crash', {}, 3000).catch(() => {});
  await wait(3500); console.log('sent');
}
try { c.ws.close(); } catch (e) {}
process.exit(0);
