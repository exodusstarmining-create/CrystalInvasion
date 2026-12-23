// Talks to the game inside the app's web view through Chrome's DevTools protocol. Only test copies of the app
// (debug builds) allow this. Needs Node 22 (built-in fetch and WebSocket).
//   node cdp.mjs <port> eval '<js>'     run a line of JavaScript in the page and print the result
//   node cdp.mjs <port> play <seconds>  play: slide the cannon with a finger and swipe up to fire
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
} else if (cmd === 'play') {
  const [W, H] = JSON.parse(await ev('JSON.stringify([innerWidth,innerHeight])', 15000)), y = H * 0.86, t0 = Date.now();
  const touch = (type, x, yy) => send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y: yy, id: 1 }] }, 15000);
  let shots = 0, x = W / 2;
  while (Date.now() - t0 < +arg * 1000) {
    try {
      const to = W * (0.15 + 0.7 * Math.random());
      await touch('touchStart', x, y);
      for (let i = 1; i <= 6; i++) { await touch('touchMove', x + (to - x) * i / 6, y); await wait(25); }
      for (let i = 1; i <= 4; i++) { await touch('touchMove', to, y - i * 28); await wait(16); }
      await touch('touchEnd'); x = to; shots++; await wait(500);
      if (shots % 8 === 0) await ev(`(()=>{ if (__ci.state !== 'play') { const b = ['btnNext','btnCont'].map(i => document.getElementById(i)).find(e => e.offsetParent); if (b) b.click(); } })()`);
    } catch (e) { console.log('NOT ANSWERING', e.message); await wait(2000); }
  }
  console.log(shots + ' swipes; ' + await ev(`JSON.stringify({state:__ci.state, level:__ci.level, score:__ci.score, lives:__ci.lives, shots:__ci.shotsFired, fps:Math.round(__ci.fps)})`));
}
try { c.ws.close(); } catch (e) {}
process.exit(0);
