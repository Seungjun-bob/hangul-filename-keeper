// 진짜 크롬에 확장을 넣고 파일을 올려 본다. 사용: node test/chrome.mjs [다른 브라우저의 실행 파일]
// 크롬은 사람이 고르거나 끌어다 놓은 이름을 풀어서 넘긴다. 여기서는 풀린 이름의 파일을 바로 넣어 같은 상황을 만든다. 사람 손으로 하는 시험은 따로 해야 한다
import http from 'http'; import fs from 'fs'; import os from 'os'; import path from 'path'; import { spawn } from 'child_process'; import { fileURLToPath } from 'url';
const ext = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'chrome'), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jaso-chrome-')), D = (s) => s.normalize('NFD');
const put = (p, t = '내용') => { fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, t); return p; };
const two = [put(path.join(tmp, D('견적서 값싼 닭볶음.txt'))), put(path.join(tmp, D('회의실 뷔페.txt')))], eng = put(path.join(tmp, 'report final.txt'));
const dir = path.join(tmp, D('보고서 폴더')); put(path.join(dir, D('안쪽 폴더'), D('없앨 것.txt'))); put(path.join(dir, 'plain.txt'));
const many = path.join(tmp, D('많은 폴더')); for (let i = 0; i < 3000; i++) put(path.join(many, D(`파일 ${i}.txt`)), '');
const kind = (s) => (s === undefined || s === null ? '없음' : s === s.normalize('NFC') ? '합쳐짐' : '풀어짐'), wait = (ms) => new Promise((r) => setTimeout(r, ms));
let up = {};
const js = String.raw`
const q = (s) => document.querySelector(s), R = window.R = {}, send = (u, d) => fetch('/up/' + u, { method: 'POST', body: d }), names = (l) => [...l].map((f) => f.name);
const inner = (f) => { const d = new FormData(); d.append('a', f); return d.get('a').name; };
window.picked = async () => {
  const l = q('#i').files, d = new FormData(), e = new FormData(); R.read = names(l); R.same = q('#i').files === l; R.text = await l[0].text(); R.value = q('#i').value;
  for (const f of l) { d.append('a', f); e.append('a', f, f.name); } await send('fetch', d); await send('named', e); await send('formdata', new FormData(q('#f')));
  await new Promise((r) => { const x = new XMLHttpRequest(); x.onload = r; x.open('POST', '/up/xhr'); x.send(d); });
  const w = new Worker('/w.js'); w.postMessage(l[0]); R.worker = [await new Promise((r) => (w.onmessage = (m) => r(m.data)))]; q('#f').submit(); };
window.shadow = () => { q('#s').shadowRoot.querySelector('form').submit(); };
window.english = () => { const i = q('#e'), f = i.files[0]; R.eng = [f.name, i.files === i.files, f === i.files[0]].join(); };
window.cleared = () => { const i = q('#i'); i.value = ''; R.cleared = i.files.length; };
window.folder = async () => { const l = q('#d').files; R.paths = [...l].map((f) => f.webkitRelativePath); const d = new FormData(); for (const f of l) d.append('a', f); await send('folder', d); await send('folderform', new FormData(q('#g'))); };
window.many = () => { const t = performance.now(), i = q('#m'); let n = 0; for (let k = 0; k < i.files.length; k++) n += i.files[k].name.length; R.many = [i.files.length, Math.round(performance.now() - t)]; };
window.frames2 = async () => { for (const [k, u] of [['srcdoc', null], ['blob', URL.createObjectURL(new Blob(['<p>x'], { type: 'text/html' }))]]) { const f = document.createElement('iframe'); if (u) f.src = u; else f.srcdoc = '<p>x'; document.body.append(f); await new Promise((r) => (f.onload = r));
  const W = f.contentWindow, x = new W.File(['a'], '다른 틀 값싼.txt'.normalize('NFD')), d = new W.FormData(), h = new FormData(); d.append('a', x); h.append('a', x); R[k] = [d.get('a').name, h.get('a').name]; } };
addEventListener('dragover', (e) => e.preventDefault());
addEventListener('drop', (e) => { e.preventDefault(); const t = e.dataTransfer, n = [...t.items].map((i) => i.webkitGetAsEntry()), a = [...t.items].map((i) => i.getAsFile()), hs = [...t.items].map((i) => i.getAsFileSystemHandle()); R.dropFiles = names(t.files); R.dropItems = a.map(inner);
  window.dropped = (async () => { R.handles = []; for (const h of await Promise.all(hs)) { R.handles.push(h.name); if (h.kind === 'file') R.handles.push(inner(await h.getFile())); else for await (const [, c] of h.entries()) R.handles.push(c.name); }
    R.entries = []; R.found = []; const go = async (n, root) => { R.entries.push(n.name, n.fullPath); if (n.isFile) { R.entries.push(inner(await new Promise((r, x) => n.file(r, x)))); R.found.push(await new Promise((r) => n.filesystem.root.getFile(n.fullPath, {}, (x) => r(x.fullPath), (x) => r('못 찾음 ' + x.name)))); } else for (const c of await new Promise((r, x) => n.createReader().readEntries(r, x))) await go(c); }; for (const x of n) if (x) await go(x); })(); });
q('#s').attachShadow({ mode: 'open' }).innerHTML = '<form method=post action=/up/shadow enctype=multipart/form-data target=t><input type=file name=a></form>';
`;
const srv = http.createServer((q, r) => { const b = []; q.on('data', (x) => b.push(x)); q.on('end', () => {
  if (q.method === 'POST') { const t = Buffer.concat(b).toString('utf8'); up[q.url.slice(4)] = [...t.matchAll(/filename="([^"]*)"/g)].map((m) => m[1]); }
  r.setHeader('content-type', q.url.endsWith('.js') ? 'text/javascript' : 'text/html; charset=utf-8'); r.setHeader('content-security-policy', "script-src 'self'");
  r.end(q.url === '/p.js' ? js : q.url === '/w.js' ? 'onmessage=(e)=>postMessage(e.data.name)' : q.url !== '/' ? '' : '<!doctype html><meta charset=utf-8><form id=f method=post action=/up/submit enctype=multipart/form-data target=t><input type=file id=i name=a multiple></form><input type=file id=e><form id=g><input type=file id=d name=a webkitdirectory></form><input type=file id=m webkitdirectory><div id=s></div><div id=z style="position:fixed;right:0;bottom:0;width:200px;height:200px;background:#eee;z-index:9"></div><iframe name=t></iframe><script src=/p.js></script>'); }); });
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
async function run(on) {
  up = {}; const ch = spawn(process.argv[2] || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', ['--headless=new', '--use-mock-keychain', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging', '--no-first-run', '--user-data-dir=' + path.join(tmp, 'p' + on), 'about:blank'], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
  let id = 0, buf = ''; const P = {}; ch.stdio[4].on('data', (d) => { buf += d; let k; while ((k = buf.indexOf('\0')) >= 0) { const m = JSON.parse(buf.slice(0, k)); buf = buf.slice(k + 1); if (P[m.id]) P[m.id](m); } });
  const c = (method, params = {}, sessionId) => new Promise((ok, no) => { P[++id] = (m) => (m.error ? no(new Error(method + ' ' + m.error.message)) : ok(m.result)); ch.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0'); });
  try {
    if (on) await c('Extensions.loadUnpacked', { path: ext });
    const { targetId } = await c('Target.createTarget', { url: 'about:blank' }), { sessionId: s } = await c('Target.attachToTarget', { targetId, flatten: true });
    const ev = async (x) => { const v = await c('Runtime.evaluate', { awaitPromise: true, returnByValue: true, expression: x }, s); if (v.exceptionDetails) throw new Error(x + ' ' + (v.exceptionDetails.exception?.description || v.exceptionDetails.text)); return v.result.value; };
    const set = async (x, files) => { const { result } = await c('Runtime.evaluate', { expression: x }, s); await c('DOM.setFileInputFiles', { objectId: result.objectId, files }, s); await wait(150); };
    await c('Page.enable', {}, s); await c('Page.navigate', { url: `http://127.0.0.1:${srv.address().port}/` }, s); for (let i = 0; i < 40 && !(await ev('!!window.R')); i++) await wait(100);
    await set("document.querySelector('#i')", two); await ev('picked()'); await wait(400); await ev('cleared()');
    await set("document.querySelector('#s').shadowRoot.querySelector('input')", [two[0]]); await ev('shadow()'); await wait(300);
    await set("document.querySelector('#e')", [eng]); await ev('english()'); await set("document.querySelector('#d')", [dir]); await wait(300); await ev('folder()'); await set("document.querySelector('#m')", [many]); await wait(700); await ev('many()'); await ev('frames2()');
    const at = await ev("(()=>{const b=document.querySelector('#z').getBoundingClientRect();return {x:b.x+100,y:b.y+100}})()");
    const data = { items: [], files: [two[0], dir], dragOperationsMask: 1 }; for (const type of ['dragEnter', 'dragOver', 'drop']) await c('Input.dispatchDragEvent', { type, ...at, data }, s); await wait(300); await ev('dropped');
    return { R: await ev('R'), up: { ...up } };
  } finally { ch.kill(); }
}
let bad = 0; const t = (n, v, why) => { if (!v) bad = 1; console.log(v ? '통과' : '실패', n, v ? '' : JSON.stringify(why ?? null)); }, all = (l, n) => Array.isArray(l) && l.length === n && l.every((x) => typeof x === 'string' && kind(x) === '합쳐짐');
try {
  const a = await run(false), { R, up: u } = await run(true);
  t('확장이 없으면 풀어진 채 올라감(시험이 제대로 도는지)', kind(a.up.fetch?.[0]) === '풀어짐' && kind(a.R.dropFiles[0]) === '풀어짐', a.up);
  t('고른 파일을 사이트가 읽는 이름', all(R.read, 2), R.read); t('올리는 방법 다섯 가지', ['fetch', 'named', 'formdata', 'xhr', 'submit'].every((k) => all(u[k], 2)), u); t('내용은 그대로', R.text === '내용', R.text); t('뒤에서 도는 일꾼(Worker)에 넘긴 이름', all(R.worker, 1), R.worker);
  t('목록이 매번 같은 것', R.same); t('고른 것을 비우면 빔', R.cleared === 0, R.cleared); t('섀도 DOM 안의 폼', all(u.shadow, 1), u.shadow); t('영어 이름은 건드리지 않음', R.eng === 'report final.txt,true,true', R.eng);
  t('폴더째 고르면 경로까지', all(R.paths, 2) && R.paths.some((x) => x === '보고서 폴더/안쪽 폴더/없앨 것.txt') && R.paths.includes('보고서 폴더/plain.txt'), R.paths);
  t('폴더째 올린 경로가 확장 없을 때와 같음', JSON.stringify([...u.folder].sort()) === JSON.stringify(a.up.folder.map((x) => x.normalize('NFC')).sort()) && JSON.stringify([...u.folderform].sort()) === JSON.stringify(a.up.folderform.map((x) => x.normalize('NFC')).sort()), [u.folder, u.folderform, a.up.folder]);
  t('파일 3,000개 폴더도 느려지지 않음', R.many[0] === 3000 && R.many[1] < 500, [R.many, a.R.many]); t('안에 든 틀(srcdoc, blob)', all(R.srcdoc, 2) && all(R.blob, 2), [R.srcdoc, R.blob]);
  t('끌어다 놓은 파일', all(R.dropFiles, a.R.dropFiles.length) && all(R.dropItems.slice(0, 1), 1), [R.dropFiles, R.dropItems]); t('끌어다 놓은 폴더', all(R.entries, a.R.entries.length) && R.entries.length > 6, R.entries); t('합친 경로로 다시 찾기', R.found.length === 3 && all(R.found, 3) && !R.found.some((x) => x.startsWith('못')), R.found); t('파일 시스템 방식', all(R.handles, a.R.handles.length) && R.handles.length >= 3, R.handles);
} catch (e) { t('시험을 끝까지 돌림', false, e.message); }
srv.close(); await wait(300); fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5 }); process.exit(bad);
