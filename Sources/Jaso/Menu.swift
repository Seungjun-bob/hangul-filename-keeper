import AppKit
import JasoCore
import ServiceManagement

/// 늘 켜져 있는 쪽. 메뉴 막대 아이콘과 이름 고치기만 맡고, 창은 Panel이 따로 띄운다.
final class Menu: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let set = UserDefaults.standard, home = NSHomeDirectory(), panel = Panel()
  var engine: Engine?, update: Update?
  var recent: [Change] = [], bad: [Row] = [], asked: [Row] = [], made: [String] = [], fixed: [Row] = []
  var packing = false, note: String?, page = "check", turn = 0, stuck: [String: Stuck] = [:]
  var timer: Timer?, term: DispatchSourceSignal?
  var looking = false, lookAll = false, dotLater = false, quitting = false, saving = false
  let dotQ = DispatchQueue(label: "jaso.dots", qos: .utility)
  let store: URL = {
    let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier ?? "HangulKeeper")
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d.appendingPathComponent("recent.json")
  }()

  // MARK: 설정
  func flag(_ k: String, _ normal: Bool) -> Bool { set.object(forKey: k) == nil ? normal : set.bool(forKey: k) }
  var paused: Bool { get { set.bool(forKey: "paused") } set { set.set(newValue, forKey: "paused") } }
  var dots: Bool { get { flag("dots", true) } set { set.set(newValue, forKey: "dots") } }
  /// 점 색(맥 태그의 색 번호)
  var color: Int { get { let c = set.integer(forKey: "color"); return Tag.colors.contains(c) ? c : 6 } set { set.set(newValue, forKey: "color"); Tag.color = color } }
  var zips: Bool { get { flag("zips", true) } set { set.set(newValue, forKey: "zips") } }
  var total: Int { get { set.integer(forKey: "total") } set { set.set(newValue, forKey: "total") } }
  var kept: Set<String> { get { Set(set.stringArray(forKey: "kept") ?? []) } set { set.set(Array(newValue), forKey: "kept") } }
  /// 고칠 폴더. 0.3판까지는 셋 중 하나를 고르게 했다(place)
  var folders: [String] {
    get { set.stringArray(forKey: "folders") ?? [[Spot.usual[2]], Spot.usual, [home]][min(max(set.object(forKey: "place") as? Int ?? 1, 0), 2)] }
    set { set.set(newValue, forKey: "folders") }
  }
  /// 다른 폴더 안에 든 폴더는 두 번 보지 않게 뺀다. ~/Library는 홈 폴더를 골라도 보지 않으므로 그 안의 것은 남긴다
  var roots: [String] { let l = folders; return l.filter { f in !l.contains { o in f.hasPrefix(o + "/") && !(o == home && f.hasPrefix(home + "/Library/")) } } }
  var spots: [Spot] {
    let l = folders
    return (Spot.usual + l.filter { !Spot.usual.contains($0) }).map { Spot(path: $0, on: l.contains($0), own: !Spot.usual.contains($0), blocked: l.contains($0) && !paused && Files.list($0) == nil) }
  }
  func fresh() -> Engine {
    let e = Engine(roots: roots, skip: [home + "/Library"], kept: kept)
    e.zips = zips
    return e
  }

  func applicationDidFinishLaunching(_ n: Notification) {
    if let d = try? Data(contentsOf: store), let r = try? JSONDecoder().decode([Change].self, from: d) { recent = r }
    Tag.color = color
    let m = NSMenu()
    m.delegate = self
    item.menu = m
    panel.heard = { [weak self] in self?.hear($0) }
    panel.closed = { [weak self] in self?.asked = []; self?.made = []; self?.note = nil; self?.icon() }
    onSignal()
    icon()
    NSApp.servicesProvider = self
    NSUpdateDynamicServices()
    if !set.bool(forKey: "started") {
      let a = NSAlert()
      a.messageText = "한글 파일 이름을 알아서 고쳐 드려요"
      a.informativeText = "켜 두면 데스크탑, 문서, 다운로드에 새로 저장하는 파일의 한글 이름을 바로 고쳐요. 파일 내용은 그대로예요.\n\n전부터 있던 파일은 그대로 두고, 전송하면 이름이 깨질 파일에 빨간 점을 붙여 드려요.\n\n\(CheckView.chrome) \(CheckView.zip)\n\n맥이 폴더를 봐도 되는지 물어보면 허용을 눌러 주세요."
      a.addButton(withTitle: "켜기")
      a.addButton(withTitle: "나중에")
      NSApp.activate(ignoringOtherApps: true)
      paused = a.runModal() != .alertFirstButtonReturn
      set.set(true, forKey: "started")
      if !paused {
        if Bundle.main.bundlePath.hasPrefix("/Applications/") { try? SMAppService.mainApp.register() } // 다음에 로그인할 때도 켜지게
        open()
      }
    }
    if !paused { run(catchUp: true) }
    update = Update { [weak self] in self?.panel.run == nil && self?.packing == false }
    if set.bool(forKey: "show") { open() } // 시험용
    if set.bool(forKey: "reopen") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { _ = self.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) } }
    // "ask|파일;pack" 처럼 창에서 누른 것을 흉내 낸다
    for (i, t) in (set.string(forKey: "do") ?? "").split(separator: ";").enumerated() {
      let p = t.split(separator: "|").map(String.init)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(i)) { self.hear(Ask(what: p[0], paths: p.count > 1 ? [p[1]] : [], on: p.last == "1")) }
    }
    if set.bool(forKey: "updateNow") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.update?.quietly() } }
    timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.remember() }
    timer?.tolerance = 30
  }
  /// 끌 때 붙여 둔 점을 모두 뗀다. 앱이 꺼져 있으면 새 파일에는 점이 안 붙어서 옛 점만 남으면 헷갈리고, 앱을 지워도 파일에 남지 않게
  func applicationWillTerminate(_ n: Notification) {
    panel.run?.terminate()
    if dots { quitting = true; let e = engine ?? fresh(); dotQ.sync { e.cleanDots(all: true) } }
    remember()
    save()
  }
  /// 새 판으로 바꾸거나 홈브루로 지울 때 오는 종료 신호도 메뉴의 "종료"와 똑같이 처리한다
  func onSignal() {
    signal(SIGTERM, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    s.setEventHandler { [weak self] in self?.item.menu?.cancelTrackingWithoutAnimation(); DispatchQueue.main.async { NSApp.terminate(nil) } }
    s.resume()
    term = s
  }

  /// 꺼져 있는 동안 생긴 파일도 다시 켤 때 고치도록 어디까지 봤는지 적어 둔다
  func remember() {
    if let e = engine, e.lastEvent > 0 { set.set(NSNumber(value: e.lastEvent), forKey: "last"); set.set(Date(), forKey: "lastTime") }
  }
  func save() { if let d = try? JSONEncoder().encode(recent) { try? d.write(to: store, options: .atomic) } }

  func run(catchUp: Bool) {
    engine?.stop()
    let e = fresh()
    e.onFix = { c in DispatchQueue.main.async { self.add(c) } }
    e.onZip = { _, _ in DispatchQueue.main.async { self.total += 1; self.look(all: false) } }
    e.start(since: catchUp ? (set.object(forKey: "last") as? NSNumber)?.uint64Value : nil, from: catchUp ? set.object(forKey: "lastTime") as? Date : nil)
    engine = e
    look()
  }
  func add(_ c: Change) {
    // 같은 문서를 여러 번 저장하면 한 줄, 한 개로 센다
    if let i = recent.firstIndex(where: { $0.path == c.path }) { recent.remove(at: i) } else { total += 1 }
    recent.insert(c, at: 0)
    if recent.count > 1000 { recent.removeLast(recent.count - 1000) }
    if !saving { saving = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.saving = false; self.save() } } // 한꺼번에 많이 고칠 때 한 번만 적는다
    look(all: false)
  }

  // MARK: 보내면 깨지는 파일 세기
  /// 폴더 전체를 훑는 것은 켤 때와 창을 열 때만 하고, 평소에는 이미 아는 것만 다시 본다
  func look(all: Bool = true) {
    icon()
    if all { lookAll = true }
    guard !looking else { return }
    looking = true
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
      let (e, live, whole, known, asked, last) = DispatchQueue.main.sync { () -> (Engine?, Int, Bool, [String], [String], [String]) in
        let whole = self.lookAll
        self.looking = false
        self.lookAll = false
        return (whole ? self.engine ?? self.fresh() : nil, self.engine?.live ?? 0, whole, self.bad.map(\.path), self.asked.map(\.path), self.recent.prefix(20).map(\.path))
      }
      let rows = (whole ? e!.bad() : known).map(Row.init), bad = rows.filter(\.verdict.bad)
      self.dotQ.sync {
        guard self.dots, !self.paused, !self.quitting else { return }
        if whole { e!.cleanDots() } else { for r in rows where !r.verdict.bad { Tag.take(r.path) } }
        if Engine.dots(bad.map(\.path), live: live) { DispatchQueue.main.async { self.again() } }
      }
      if whole { malloc_zone_pressure_relief(nil, 0) } // 훑느라 쓴 메모리를 맥에 돌려준다
      let again = asked.map(Row.init), fixed = last.filter { Files.realName($0) != nil }.map(Row.init).filter { !$0.verdict.bad }
      DispatchQueue.main.async {
        self.bad = bad
        if self.asked.map(\.path) == asked { self.asked = again }
        self.fixed = fixed
        self.icon()
      }
    }
  }
  /// 방금 바뀌어 점을 미룬 파일을 1분 뒤에 다시 본다
  func again() {
    guard !dotLater else { return }
    dotLater = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 62) { self.dotLater = false; self.look(all: false) }
  }
  func undot() { let e = engine ?? fresh(); dotQ.async { e.cleanDots(all: true) } }
  /// 확인해 달라고 한 파일은 보는 폴더 밖에 있어도 같이 센다
  var askedBad: [String] { let known = Set(bad.map(\.path)); return asked.filter { $0.verdict.bad && !known.contains($0.path) }.map(\.path) }
  var count: Int { bad.count + askedBad.count }

  // MARK: 창
  func icon() {
    // 맥의 한글 입력기 표시가 "한"이라 그것과 헷갈리지 않게 ㅎㄱ을 쓴다. 깨지는 파일이 있으면 점이 붙고, 멈추면 흐려진다
    let i = NSImage(named: count > 0 && !paused ? "bar-dot" : "bar")
    i?.size = NSSize(width: 20, height: 18)
    i?.isTemplate = true
    i?.accessibilityDescription = "한글 파일명 지킴이"
    item.button?.image = i
    item.button?.appearsDisabled = paused
    item.button?.toolTip = "한글 파일명 지킴이"
    tell()
  }
  func tell() {
    guard panel.run != nil else { return }
    var s = Sight()
    s.stuck = stuck
    s.bad = Array((stuck.isEmpty ? bad : bad.filter { s.why($0) != nil } + bad.filter { s.why($0) == nil }).prefix(200)); s.count = count; s.asked = asked; s.made = made.map(Row.init); s.fixed = fixed
    s.paused = paused; s.packing = packing; s.note = note
    s.spots = spots; s.dots = dots; s.color = color; s.zips = zips; s.kept = kept.count
    s.login = SMAppService.mainApp.status == .enabled
    s.version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    s.updates = update != nil; s.auto = update?.auto ?? false
    s.page = page; s.turn = turn
    panel.tell(s)
  }
  func front(_ p: String) {
    page = p
    turn += 1
    NSApp.activate(ignoringOtherApps: true)
    if panel.run == nil { panel.start() } else { panel.yield(); tell() }
  }
  @objc func open() { front("check"); look() }
  @objc func settings() { front("settings") }
  /// 메뉴 막대가 꽉 차서 아이콘이 안 보일 때가 있다. 앱을 한 번 더 열면 확인 창을 띄운다
  func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { open(); return false }
  /// Finder에서 고르거나 앱 아이콘에 끌어다 놓은 파일
  func application(_ a: NSApplication, open urls: [URL]) { asked = urls.map { Row($0.path) }; open() }
  func files(_ b: NSPasteboard) -> [String] { (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.path) }
  /// Finder에서 우클릭하고 서비스에서 고른 파일. 보기만 하고 고치지 않는다
  @objc func checkFiles(_ b: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
    let l = files(b)
    if !l.isEmpty { asked = l.map(Row.init); open() }
  }
  /// Finder에서 우클릭하고 "압축 파일 만들기"
  @objc func packFiles(_ b: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
    let l = files(b)
    if !l.isEmpty { pack(l, show: true) }
  }
  func pack(_ l: [String], show: Bool) {
    guard !packing, !l.isEmpty else { return }
    packing = true
    note = nil
    tell()
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Pack.make(l)
      DispatchQueue.main.async {
        self.packing = false
        switch r {
        case .made(let p, let left):
          self.made.removeAll { $0 == p }
          self.made.insert(p, at: 0)
          if left > 0 { self.note = "압축할 수 없는 항목 \(left)개는 뺐어요." }
          if show, !self.set.bool(forKey: "quiet") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
        case .failed(let why):
          self.note = why
          if show { self.say("압축 파일을 만들지 못했어요", why) }
        }
        self.tell()
      }
    }
  }
  func hear(_ a: Ask) {
    switch a.what {
    case "ready": panel.yield(); tell()
    case "ask": asked = a.paths.map(Row.init); made = []; note = nil; icon()
    case "done": asked = []; made = []; note = nil; stuck = [:]; icon()
    case "fixAll": all()
    case "fix": if let p = a.paths.first { one(p) }
    case "pack": pack(asked.map(\.path), show: false)
    case "settings": settings()
    case "resume": if paused { pause() }
    case "folder": if let p = a.paths.first { folder(p, a.on) }
    case "dots": if dots != a.on { dots = a.on; if a.on { look() } else { undot() }; tell() }
    case "color": if let c = a.paths.first.flatMap(Int.init) { color = c; look(); tell() }
    case "report": report()
    case "zips": zips = a.on; engine?.zips = a.on; tell()
    case "login": login(a.on); tell()
    case "forget": kept = []; if !paused { run(catchUp: false) } else { look() }
    case "privacy": privacy()
    case "auto": update?.auto = a.on; tell()
    case "update": update?.check()
    default: break
    }
  }
  func folder(_ p: String, _ on: Bool) {
    if dots { undot() } // 빼는 폴더에 점이 남지 않게 떼고, 남은 폴더에는 다시 붙인다
    var l = folders.filter { $0 != p }
    if on { l.append(p) }
    folders = l
    if paused { look() } else { run(catchUp: false) }
  }
  func one(_ p: String) {
    DispatchQueue.global(qos: .userInitiated).async {
      var no: [String: Stuck] = [:]
      Check.repair(p, stuck: { no[$0] = $1 }) { c in DispatchQueue.main.async { self.add(c) } }
      DispatchQueue.main.async { let k = Hangul.joined(p); self.stuck = self.stuck.filter { $0.key != k && !$0.key.hasPrefix(k + "/") }.merging(no) { $1 }; self.look() }
    }
  }
  func all() {
    let e = engine ?? fresh()
    if engine == nil { e.onFix = { c in DispatchQueue.main.async { self.add(c) } } }
    let more = askedBad
    DispatchQueue.global(qos: .userInitiated).async {
      var no = e.fixAll()
      for p in more { Check.repair(p, stuck: { no[$0] = $1 }) { c in DispatchQueue.main.async { self.add(c) } } }
      DispatchQueue.main.async { self.stuck = no; self.look() }
    }
  }

  // MARK: 메뉴
  func menuNeedsUpdate(_ m: NSMenu) {
    m.removeAllItems()
    let head = NSMenuItem(title: paused ? "일시 정지 중이에요" : count > 0 ? "전송 전에 고칠 파일 \(count)개" : "고칠 파일이 없어요. 지금까지 \(total)개 고쳤어요", action: nil, keyEquivalent: "")
    head.isEnabled = false
    m.addItem(head)
    for s in spots where s.blocked { add(m, "\(s.name) 폴더에 접근할 수 없어요. 권한 설정…", #selector(privacy)) }
    add(m, "전송 가능 여부 확인…", #selector(open))
    let list = NSMenu()
    for c in recent.prefix(10) {
      let one = NSMenuItem(title: c.after, action: nil, keyEquivalent: ""), sub = NSMenu()
      add(sub, "Finder에서 보기", #selector(show(_:))).representedObject = c.path
      add(sub, "원래 이름으로 되돌리기", #selector(back(_:))).representedObject = c.id
      one.submenu = sub
      list.addItem(one)
    }
    if !recent.isEmpty {
      let r = NSMenuItem(title: "최근 고친 파일", action: nil, keyEquivalent: "")
      r.submenu = list
      m.addItem(r)
    }
    m.addItem(.separator())
    add(m, "설정…", #selector(settings)).keyEquivalent = ","
    add(m, "문제 신고…", #selector(report))
    add(m, paused ? "다시 시작" : "일시 정지", #selector(pause))
    add(m, "종료", #selector(NSApplication.terminate(_:)), NSApp).keyEquivalent = "q"
  }
  @discardableResult func add(_ m: NSMenu, _ t: String, _ s: Selector, _ target: AnyObject? = nil) -> NSMenuItem {
    let i = NSMenuItem(title: t, action: s, keyEquivalent: "")
    i.target = target ?? self
    m.addItem(i)
    return i
  }
  @objc func show(_ i: NSMenuItem) { if let p = i.representedObject as? String { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) } }
  @objc func back(_ i: NSMenuItem) {
    guard let id = i.representedObject as? UUID, let c = recent.first(where: { $0.id == id }) else { return }
    kept.insert(c.path)
    engine?.keep(c.path)
    if Files.putBack(c) {
      recent.removeAll { $0.path == c.path }
      total = max(0, total - 1)
      save()
      look(all: false)
    } else { say("되돌리지 못했어요", "파일이 옮겨졌거나 지워졌어요.") }
  }
  /// 메일 쓰기 창을 연다. 고치는 데 필요한 것만 적고 파일 이름과 폴더 이름은 넣지 않는다
  static func letter(_ version: String, dots: Bool, zips: Bool, folders: Int, bad: Int) -> URL {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    #if arch(arm64)
    let chip = "애플 칩"
    #else
    let chip = "인텔"
    #endif
    var u = URLComponents()
    u.scheme = "mailto"; u.path = "help@seisalab.com"
    u.queryItems = [URLQueryItem(name: "subject", value: "한글 파일명 지킴이 문제"),
      URLQueryItem(name: "body", value: "어떤 파일을 어떻게 했을 때 그랬는지 적어 주세요.\n\n\n\n----\n앱 \(version), 맥 \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), \(chip)\n고칠 폴더 \(folders)곳, 점 \(dots ? "켬" : "끔"), 압축 고치기 \(zips ? "켬" : "끔"), 깨지는 파일 \(bad)개")]
    return u.url!
  }
  @objc func report() { NSWorkspace.shared.open(Self.letter(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "", dots: dots, zips: zips, folders: folders.count, bad: count)) }
  @objc func privacy() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) }
  @objc func pause() {
    paused.toggle()
    if paused { engine?.stop(); engine = nil; look() } else { run(catchUp: false) }
  }
  func login(_ on: Bool) {
    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { say("바꾸지 못했어요", "앱을 응용 프로그램 폴더로 옮긴 뒤 다시 해 주세요.") }
  }
  func say(_ t: String, _ d: String) {
    let a = NSAlert()
    a.messageText = t
    a.informativeText = d
    NSApp.activate(ignoringOtherApps: true)
    a.runModal()
  }
}
