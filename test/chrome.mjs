// 진짜 크롬에 확장을 넣고 파일을 올려 본다. 사용: node test/chrome.mjs [다른 브라우저의 실행 파일]. 엣지와 웨일도 같은 엔진이라 이걸로 본다
import http from 'http'; import fs from 'fs'; import os from 'os'; import path from 'path'; import { spawn } from 'child_process'; import { fileURLToPath } from 'url';
const ext = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'chrome'), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jaso-chrome-'));
const file = path.join(tmp, '견적서 최종.txt'.normalize('NFD')); fs.writeFileSync(file, '내용');
const done = path.join(tmp, '고친 견적서.txt'.normalize('NFC')); fs.writeFileSync(done, '내용');
const kind = (s) => (s === undefined ? '없음' : s === s.normalize('NFC') ? '합쳐짐' : '풀어짐'), wait = (ms) => new Promise((r) => setTimeout(r, ms));
let got = {};
const srv = http.createServer((q, r) => { const b = []; q.on('data', (x) => b.push(x)); q.on('end', () => {
  if (q.method === 'POST') { const t = Buffer.concat(b).toString('utf8'); got[q.url.slice(1)] = kind((t.match(/filename="([^"]*)"/) || [])[1]) + (t.includes('내용') ? '' : ' 내용 없음'); }
  r.setHeader('content-type', 'text/html; charset=utf-8'); r.setHeader('content-security-policy', "script-src 'self'"); r.end('<form id=f method=post action=/form enctype=multipart/form-data target=t><input type=file id=i name=a multiple></form><input type=file id=j><iframe name=t></iframe>'); }); });
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
async function run(on) {
  got = {}; const ch = spawn(process.argv[2] || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', ['--headless=new', '--use-mock-keychain', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging', '--no-first-run', '--user-data-dir=' + path.join(tmp, on ? 'b' : 'a'), 'about:blank'], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
  let id = 0, buf = ''; const P = {}; ch.stdio[4].on('data', (d) => { buf += d; let k; while ((k = buf.indexOf('\0')) >= 0) { const m = JSON.parse(buf.slice(0, k)); buf = buf.slice(k + 1); if (P[m.id]) P[m.id](m); } });
  const c = (method, params = {}, sessionId) => new Promise((ok, no) => { P[++id] = (m) => (m.error ? no(new Error(method + ' ' + m.error.message)) : ok(m.result)); ch.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0'); });
  try {
    if (on) await c('Extensions.loadUnpacked', { path: ext });
    const { targetId } = await c('Target.createTarget', { url: 'about:blank' }), { sessionId: s } = await c('Target.attachToTarget', { targetId, flatten: true });
    await c('Page.enable', {}, s); await c('Page.navigate', { url: `http://127.0.0.1:${srv.address().port}/` }, s); await wait(800);
    const { root } = await c('DOM.getDocument', {}, s), { nodeId } = await c('DOM.querySelector', { nodeId: root.nodeId, selector: '#i' }, s); await c('DOM.setFileInputFiles', { nodeId, files: [file] }, s); await c('DOM.querySelector', { nodeId: root.nodeId, selector: '#j' }, s).then((n) => c('DOM.setFileInputFiles', { nodeId: n.nodeId, files: [done] }, s));
    const v = await c('Runtime.evaluate', { awaitPromise: true, returnByValue: true, expression: `(async()=>{const i=document.getElementById('i'),g=document.getElementById('f'),f=i.files[0],d=new FormData();d.append('a',f);await fetch('/fetch',{method:'POST',body:d});
      const e=new FormData();e.append('a',f,f.name);await fetch('/named',{method:'POST',body:e});const x=new XMLHttpRequest();await new Promise(r=>{x.onload=r;x.open('POST','/xhr');x.send(new FormData(g))});
      const t=new DataTransfer();t.items.add(new File(['내용'],'끌어다 놓기.txt'.normalize('NFD')));const h=new FormData();h.append('a',t.files[0]);await fetch('/drop',{method:'POST',body:h});const q=new FormData();q.append('a',document.getElementById('j').files[0]);await fetch('/fixed',{method:'POST',body:q});g.submit();await new Promise(r=>setTimeout(r,500));return f.name})()` }, s);
    return { '페이지에 보이는 이름': kind(v.result.value), ...got };
  } finally { ch.kill(); }
}
let bad = 1;
try { const [a, b] = await Promise.all([run(false).then((x) => ({ ...x })), wait(4500).then(() => run(true))]); console.log('확장 없이', JSON.stringify(a)); console.log('확장 넣고', JSON.stringify(b)); bad = a.fixed === '합쳐짐' && Object.keys(b).length === 7 && Object.values(b).every((x) => x === '합쳐짐') ? 0 : 1; console.log(a.fixed === '합쳐짐' ? '통과 고친 파일은 확장 없이도 그대로 올라감' : '실패 고친 파일이 확장 없이 올리면 다시 풀어짐'); console.log(bad ? '실패' : '통과', '안 고친 파일도 확장을 넣으면 합쳐짐'); } catch (e) { console.log('실패', e.message); }
srv.close(); await wait(500); fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5 }); process.exit(bad);
