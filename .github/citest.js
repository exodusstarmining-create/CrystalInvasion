// Test builds of the iPhone app only: runs inside the game's page (ios/UITests/PlayTest.swift does the touching) and writes
// down what the page sees: its size, the art, the sound, and once every two seconds how the game stands.
(async () => {
  const say = m => { try { window.webkit.messageHandlers.ci.postMessage({ cmd: 'test', msg: String(m) }); } catch (e) {} };
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const inset = side => { const d = document.createElement('div'); d.style.cssText = 'position:fixed;width:1px;visibility:hidden;height:env(safe-area-inset-' + side + ',0px)';
    document.body.appendChild(d); const h = Math.round(d.getBoundingClientRect().height); d.remove(); return h; };
  const g = window.__ci;
  if (!g) { say('FAIL no game'); return; }
  say('page ' + JSON.stringify({ size: innerWidth + 'x' + innerHeight + '@' + devicePixelRatio, safe: ['top', 'right', 'bottom', 'left'].map(inset), canvas: document.getElementById('cv').getBoundingClientRect().toJSON(),
    version: document.getElementById('verTap').textContent, app: Object.keys(window.CIApp || {}).length, saved: !!localStorage.getItem('ciSave'), scores: g.scores }));
  if (window.CI_AUTO) setTimeout(() => { if (g.state === 'title') { const c = document.getElementById('btnContinue'); if (c.hidden) g.startGame(); else c.click(); } }, 14000);      // the iPhone Duo run has nobody to press Play
  // how long the page really took: frames drawn and seconds since it opened, until the menu
  let frames = 0; const t0 = performance.now(), n0 = Date.now(); (function f() { frames++; if (g.state !== 'intro') say('menu after ' + Math.round(performance.now()) + ' ms, ' + frames + ' frames in ' + (Date.now() - n0) + ' ms, Continue offered: ' + !document.getElementById('btnContinue').hidden); else requestAnimationFrame(f); })();
  let last = '';
  setInterval(() => {
    const st = JSON.stringify({ state: g.state, on: [...document.querySelectorAll('.ov.on')].map(e => e.id).join(), level: g.level, score: g.score, lives: g.lives, shots: g.shotsFired,
      fps: Math.round(g.fps), sound: g.AC && g.AC.state, music: g.MUS.cur && g.MUS.cur.k + (g.MUS.cur.ready ? '' : ' loading'), art: !!g.art('gems'), priv: g.priv });
    const key = st.replace(/"fps":\d+/, ''); if (key !== last || g.state === 'play') say('state ' + st); last = key;
  }, 2000);
  setInterval(() => { const n = ['btnNext', 'btnCont'].map(i => document.getElementById(i)).find(e => e.offsetParent); if (n) n.click(); }, 3000);   // carry on after a level or a lost run
  // the music on this phone: are the files whole, do both layers match, and is the join in each loop where it should be?
  for (let i = 0; i < 60 && !g.AC; i++) await sleep(1000);
  await sleep(40000);
  for (const k of Object.keys(g.TRACKS)) {
    const want = g.TRACKS[k].len + 0.6, bufs = await Promise.all(g.TRACKS[k].f.map(f => fetch('music/' + f + '.mp3').then(r => r.arrayBuffer()).then(b => new Promise((ok, no) => new OfflineAudioContext(2, 1, 32000).decodeAudioData(b, ok, no))).catch(e => null)));
    say('music ' + k + ' ' + bufs.map(b => { if (!b) return 'NOT READ';
      const d = b.getChannelData(0), L = Math.round(g.TRACKS[k].len * b.sampleRate), n = Math.round(0.5 * b.sampleRate); let ab = 0, aa = 0, bb = 0;
      for (let i = 1000; i < n; i++) { const p = d[i], q = d[i + L] || 0; ab += p * q; aa += p * p; bb += q * q; }
      return b.duration.toFixed(3) + ' s (made ' + want.toFixed(3) + '), join match ' + (ab / Math.sqrt(aa * bb || 1)).toFixed(3); }).join(' | '));
  }
})();
