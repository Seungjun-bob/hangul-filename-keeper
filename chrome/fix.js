// 맥 크롬은 파일을 받을 때 한글 이름을 ㅎㅏㄴㄱㅡㄹ처럼 푼다. 사이트가 파일을 받는 자리에서 이름만 합친 파일로 바꿔 준다.
// 파일 내용은 읽지 않고 어디로도 보내지 않는다. 풀린 한글이 없으면 원래 것을 그대로 돌려준다.
(() => {
  const split = /[\u1100-\u1112][\u1161-\u1175]|[\uac00-\ud7a3][\u11a8-\u11c2]/;
  const join = (s) => (typeof s === 'string' && split.test(s) ? s.replace(/[\u1100-\u11ff\uac00-\ud7a3]+/g, (x) => x.normalize('NFC')) : s);
  const own = (c, k) => (c ? Object.getOwnPropertyDescriptor(c.prototype, k) : undefined);
  const change = (p, k, what, make) => { const d = p && Object.getOwnPropertyDescriptor(p, k); if (d && typeof d[what] === 'function' && d.configurable) Object.defineProperty(p, k, { ...d, [what]: make(d[what]) }); };
  const getter = (c, k, make) => change(c && c.prototype, k, 'get', make), method = (c, k, make) => change(c && c.prototype, k, 'value', make);

  const rawName = own(File, 'name').get, rawPath = own(File, 'webkitRelativePath').get, rawFiles = own(DataTransfer, 'files').get, inFiles = own(HTMLInputElement, 'files');
  const made = new WeakMap(), paths = new WeakMap(), lists = new WeakMap();

  // 이름이 풀린 파일이면 합친 파일을, 아니면 받은 것을 그대로. 다른 프레임에서 온 파일도 알아본다
  const fix = (f) => {
    let name, path;
    try { name = rawName.call(f); path = rawPath.call(f); } catch { return f; }
    if (!split.test(name) && !split.test(path)) return f;
    let g = made.get(f);
    if (!g) {
      g = new File([f], join(name), { type: f.type, lastModified: f.lastModified });
      if (path) { // 폴더째 고른 파일은 폴더 경로도 지킨다
        paths.set(g, join(path));
        Object.defineProperty(g, 'webkitRelativePath', { value: join(path), configurable: true, enumerable: true });
      }
      made.set(f, g);
    }
    return g;
  };
  // 같은 목록은 한 번만 본다. 비우거나 새로 고르면 개수나 첫 파일이 달라진다
  const list = (l) => {
    if (!l || !l.length) return l;
    const old = lists.get(l);
    if (old && old.n === l.length && old.first === l[0]) return old.out;
    const a = [...l], b = a.map(fix);
    let out = l;
    if (b.some((f, i) => f !== a[i])) { const d = new DataTransfer(); for (const f of b) d.items.add(f); out = rawFiles.call(d); }
    lists.set(l, { n: a.length, first: a[0], out });
    return out;
  };

  getter(HTMLInputElement, 'files', (get) => function () { return list(get.call(this)); });
  getter(DataTransfer, 'files', (get) => function () { return list(get.call(this)); });
  method(DataTransferItem, 'getAsFile', (old) => function getAsFile() { return fix(old.call(this)); });
  method(self.FileSystemFileHandle, 'getFile', (old) => function getFile() { return old.call(this).then(fix); });
  getter(self.FileSystemHandle, 'name', (get) => function () { return join(get.call(this)); });

  // 끌어다 놓은 폴더. 크롬은 이 부품을 이름으로 내놓지 않아서, 처음 받은 것을 보고 그 틀을 한 번만 고친다.
  // 합친 경로로 다시 찾을 때는 크롬이 아는 원래 경로로 바꿔 준다
  const real = new Map(), seen = new WeakSet(), show = (s) => { const t = join(s); if (t !== s) real.set(t, s); return t; };
  const see = (e) => {
    for (let p = e && Object.getPrototypeOf(e); p && p !== Object.prototype && !seen.has(p); p = Object.getPrototypeOf(p)) {
      seen.add(p);
      for (const k of ['name', 'fullPath']) change(p, k, 'get', (get) => function () { see(this); return show(get.call(this)); });
      for (const k of ['isFile', 'isDirectory']) change(p, k, 'get', (get) => function () { see(this); return get.call(this); });
      change(p, 'filesystem', 'get', (get) => function () { const f = get.call(this); see(f && f.root); return f; });
      change(p, 'file', 'value', (old) => function file(ok, ...rest) { return typeof ok === 'function' ? old.call(this, (f) => ok(fix(f)), ...rest) : old.call(this, ok, ...rest); });
      for (const k of ['getFile', 'getDirectory']) change(p, k, 'value', (old) => function (path, ...rest) { return old.call(this, real.get(path) ?? path, ...rest); });
    }
    return e;
  };
  method(DataTransferItem, 'webkitGetAsEntry', (old) => function webkitGetAsEntry() { return see(old.call(this)); });
  getter(HTMLInputElement, 'webkitEntries', (get) => function () { const l = get.call(this); if (l) for (const e of l) see(e); return l; });

  for (const k of ['append', 'set']) method(FormData, k, (old) => function (key, v, name) {
    if (arguments.length !== 2) return arguments.length > 2 ? old.call(this, key, v, join(name)) : old.apply(this, arguments);
    const f = fix(v), path = paths.get(f);
    return path ? old.call(this, key, f, path) : old.call(this, key, f);
  });

  // 자바스크립트 없이 폼을 바로 제출하는 사이트. 고르자마자 칸 안의 파일을 바꿔 두고, 폴더는 제출할 때 바꾼다
  addEventListener('input', (e) => {
    const t = e.composedPath()[0];
    if (!t || t.tagName !== 'INPUT' || t.type !== 'file' || t.webkitdirectory) return;
    const l = inFiles.get.call(t), g = list(l);
    if (g !== l) inFiles.set.call(t, g);
  }, true);
  addEventListener('formdata', (e) => {
    const a = [...e.formData.entries()];
    if (!a.some(([, v]) => typeof v !== 'string' && fix(v) !== v)) return;
    for (const [k] of a) e.formData.delete(k);
    for (const [k, v] of a) e.formData.append(k, v);
  }, true);
})();
