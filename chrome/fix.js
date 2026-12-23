// 앱이 고치지 않은 파일은 크롬에 풀어진 이름 그대로 올라간다. 올리기 직전에 이름만 합친다. 파일 내용은 보지 않고 어디로도 보내지 않는다.
(() => {
  const split = /[\u1100-\u1112][\u1161-\u1175]|[\uac00-\ud7a3][\u11a8-\u11c2]/;
  const join = (s) => (typeof s === 'string' && split.test(s) ? s.replace(/[\u1100-\u11ff\uac00-\ud7a3]+/g, (x) => x.normalize('NFC')) : s);
  const raw = Object.getOwnPropertyDescriptor(File.prototype, 'name').get;
  const path = Object.getOwnPropertyDescriptor(File.prototype, 'webkitRelativePath');
  const redo = (f) => new File([f], join(raw.call(f)), { type: f.type, lastModified: f.lastModified });
  const bad = (f) => f instanceof File && split.test(raw.call(f));
  const swap = (proto, key, get) => Object.defineProperty(proto, key, { get, configurable: true, enumerable: true });

  swap(File.prototype, 'name', function () { return join(raw.call(this)); });
  if (path) swap(File.prototype, 'webkitRelativePath', function () { return join(path.get.call(this)); });
  for (const p of [self.FileSystemHandle, self.FileSystemEntry]) {
    const d = p && Object.getOwnPropertyDescriptor(p.prototype, 'name');
    if (d && d.get) swap(p.prototype, 'name', function () { return join(d.get.call(this)); });
  }
  for (const k of ['append', 'set']) {
    const old = FormData.prototype[k];
    FormData.prototype[k] = function (n, v, name) {
      if (arguments.length > 2) return old.call(this, n, v, join(name));
      return old.call(this, n, bad(v) ? redo(v) : v);
    };
  }
  // 파일 고르기 칸에 담긴 파일도 바꿔 둔다. 폴더째 고른 경우는 경로가 사라지므로 그대로 둔다.
  document.addEventListener('change', (e) => {
    const t = e.target;
    if (!(t instanceof HTMLInputElement) || t.type !== 'file' || t.webkitdirectory || ![...t.files].some(bad)) return;
    const d = new DataTransfer();
    for (const f of t.files) d.items.add(bad(f) ? redo(f) : f);
    t.files = d.files;
  }, true);
})();
