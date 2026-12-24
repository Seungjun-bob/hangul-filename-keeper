import CoreServices
import Foundation

/// 폴더를 지켜보다가 새로 생기거나 바뀐 이름을 고친다.
public final class Engine {
  public var onFix: ((Change) -> Void)?
  public var onZip: ((String, Int) -> Void)?
  /// 새로 만든 압축 안의 이름도 고칠지
  public var zips = true
  public let roots: [String]
  let skip: Set<String>
  private let q = DispatchQueue(label: "jaso.engine", qos: .utility)
  private var stream: FSEventStreamRef?
  private var kept: Set<String>
  /// n: 내용은 그대로인데 이름만 되돌아온 수, saves: 새로 저장한 수, saved: 마지막으로 고칠 때 파일의 저장 시각
  private struct Try { var n = 1, saves = 1, since: Date, last: Date, saved: timespec }
  private var tries: [String: Try] = [:]
  private var later = Set<String>()
  /// 10분에 이만큼까지는 저장할 때마다 바로 고치고, 넘으면 breath초에 한 번씩
  var many = 30, breath = 10.0
  private var waiting: [String: (size: off_t, time: Int)] = [:]

  /// kept: 쓰는 사람이 되돌린 파일. 다시 고치지 않는다.
  public init(roots: [String], skip: Set<String> = [], kept: Set<String> = []) {
    self.roots = roots.map { p in realpath(p, nil).map { defer { free($0) }; return String(cString: $0) } ?? p }
    self.skip = skip
    self.kept = Set(kept.map(Hangul.joined))
  }
  deinit { stop() }

  public var lastEvent: UInt64 { stream.map { FSEventStreamGetLatestEventId($0) } ?? 0 }

  /// 새로 저장된 것으로 칠 일. 열어 보기만 해도 맥이 꼬리표(확장 속성)를 붙이는데 그런 알림은 넘긴다
  static let saved = UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemModified)
  /// 이때부터 바뀐 파일만 저절로 고친다. 옛날 파일은 쓰는 사람이 고치기를 누를 때만
  private var from = 0
  /// 이때부터 생긴 파일은 곧 고칠 것이라 점을 미룬다. 멈췄다 켠 것이면 켠 바로 그때, 꺼져 있던 동안의 것까지 고칠 때는 from과 같다
  public private(set) var live = 0

  @discardableResult public func start(since: UInt64? = nil, from date: Date? = nil) -> Bool {
    stop()
    from = date.map { Int($0.timeIntervalSince1970) - 2 } ?? (since == nil ? Int(Date().timeIntervalSince1970) - 2 : 0)
    live = date == nil && since == nil ? Int(Date().timeIntervalSince1970) : from
    var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
    let cb: FSEventStreamCallback = { _, info, n, paths, flags, _ in
      let me = Unmanaged<Engine>.fromOpaque(info!).takeUnretainedValue()
      let a = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as! [String]
      me.handle((0..<n).map { (a[$0], flags[$0]) })
    }
    let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes
    guard let s = FSEventStreamCreate(nil, cb, &ctx, roots as CFArray, since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, UInt32(flags)) else { return false }
    // 빼는 곳 안에 직접 고른 폴더(구글 드라이브 같은)가 있으면 알림은 다 받고 아래에서 거른다
    if !skip.isEmpty, !roots.contains(where: { r in skip.contains { r.hasPrefix($0 + "/") } }) { FSEventStreamSetExclusionPaths(s, Array(skip.prefix(8)) as CFArray) }
    FSEventStreamSetDispatchQueue(s, q)
    stream = s
    return FSEventStreamStart(s)
  }

  public func stop() {
    guard let s = stream else { return }
    stream = nil
    FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s)
  }

  public func keep(_ path: String) { q.sync { _ = kept.insert(Hangul.joined(path)) } }

  /// 지켜보는 곳 안이고, 건드리면 안 되는 폴더 속이 아닌가
  func watched(_ folder: String) -> Bool {
    guard let r = roots.filter({ folder == $0 || folder.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) else { return false }
    if skip.contains(where: { $0.hasPrefix(r + "/") && (folder == $0 || folder.hasPrefix($0 + "/")) }) { return false }
    return !folder.dropFirst(r.count).split(separator: "/").contains { Rules.leaveInside(String($0)) }
  }

  func handle(_ events: [(String, FSEventStreamEventFlags)]) {
    var seen = Set<String>(), inside = Set<String>(), missed = Set<String>()
    for (raw, f) in events {
      let p = raw.count > 1 && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
      if f & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 { missed.insert(p); continue } // 맥이 알림을 건너뛴 경우
      if f & Self.saved == 0 { continue }
      let folder = (p as NSString).deletingLastPathComponent, name = (p as NSString).lastPathComponent
      if Rules.leaveName(name) { continue } // 받는 중인 파일처럼 쉴 새 없이 바뀌는 것
      // 알림이 온 파일만 본다. 같은 폴더의 옛날 파일은 건드리지 않는다
      if seen.insert(p).inserted, watched(folder), let real = Files.realName(p) {
        if fresh(folder, real), !Tag.echo(folder + "/" + real) { one(folder, real) }
        if !Hangul.isSplit(real), Rules.ext(real) != "zip" { Tag.take(p) } // 쓰는 사람이 이름을 바꿔 괜찮아진 파일
      }
      // 다른 곳에서 통째로 옮겨 온 폴더는 안쪽 알림이 오지 않는다
      if f & UInt32(kFSEventStreamEventFlagItemIsDir) != 0, f & UInt32(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemCreated) != 0 { inside.insert(p) }
      if Rules.ext(p) == "zip", watched(folder) { waitZip(Hangul.joined(p)) }
    }
    for d in inside where watched(d) { Files.walk(d, deep: true, skip: skip) { self.one($0, $1) } }
    for d in missed {
      for r in watched(d) ? [d] : roots.filter({ $0.hasPrefix(d) }) { Files.walk(r, deep: true, skip: skip) { if Files.arrived($0 + "/" + $1) >= self.from { self.one($0, $1) } } }
    }
  }

  private func fresh(_ folder: String, _ name: String) -> Bool {
    var s = stat()
    return from == 0 || (lstat(folder + "/" + name, &s) == 0 && s.st_ctimespec.tv_sec >= from)
  }
  private func one(_ folder: String, _ name: String) {
    guard Hangul.isSplit(name), !kept.contains(Hangul.joined(folder + "/" + name)) else { return }
    guard mayTry(Hangul.joined(folder + "/" + name), folder + "/" + name) else { return }
    if case .fixed(let c) = Files.fixName(folder: folder, name: name) { onFix?(c) }
  }
  /// 문서를 열어 두고 다시 저장하면 프로그램이 이름을 또 풀어 놓는다. 그때마다 고친다.
  /// 내용은 그대로인데 이름만 되돌아오면 다른 프로그램과 다투는 것이라 10분에 세 번까지만 고치고 물러난다
  private func mayTry(_ p: String, _ real: String) -> Bool {
    var s = stat()
    guard lstat(real, &s) == 0 else { return false }
    let now = Date(), at = s.st_mtimespec
    if tries.count > 5000 { tries = tries.filter { now.timeIntervalSince($0.value.since) < 600 } }
    guard var t = tries[p], now.timeIntervalSince(t.since) < 600 else { tries[p] = Try(since: now, last: now, saved: at); return true }
    if at.tv_sec == t.saved.tv_sec, at.tv_nsec == t.saved.tv_nsec { t.n += 1; tries[p] = t; return t.n <= 3 }
    // 쉴 새 없이 다시 쓰는 프로그램도 있어서 많아지면 쉬엄쉬엄 고친다. 마지막에 저장한 것은 꼭 고친다
    if t.saves >= many, now.timeIntervalSince(t.last) < breath {
      if later.insert(p).inserted { q.asyncAfter(deadline: .now() + breath) { [weak self] in
        guard let self else { return }
        self.later.remove(p)
        if self.stream != nil, let n = Files.realName(p) { self.one((p as NSString).deletingLastPathComponent, n) }
      } }
      return false
    }
    t.n = 1; t.saves += 1; t.last = now; t.saved = at; tries[p] = t
    return true
  }

  /// 압축이 다 만들어질 때까지 기다렸다가 고친다
  private func waitZip(_ p: String) {
    guard zips else { return }
    let known = waiting[p] != nil
    waiting[p] = waiting[p] ?? (-1, 0)
    if !known { q.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.checkZip(p) } }
  }
  private func checkZip(_ p: String) {
    var s = stat()
    guard let old = waiting[p], lstat(p, &s) == 0, !kept.contains(p) else { waiting[p] = nil; return }
    if s.st_size != old.size || s.st_mtimespec.tv_sec != old.time {
      waiting[p] = (s.st_size, s.st_mtimespec.tv_sec)
      q.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.checkZip(p) }
      return
    }
    waiting[p] = nil
    if !Zip.isDownloaded(p), case .fixed(let n) = Zip.fix(p) { onZip?(p, n) }
  }

  /// 지금 보내면 깨지는 파일
  public func bad(limit: Int = 500) -> [String] {
    let kept = q.sync { self.kept } // 세는 동안에도 고치기는 계속 돌아간다
    var out: [String] = []
    for r in roots { let keeps = Files.disk(r) == .keeps; Files.walk(r, deep: true, skip: skip) { f, n in
      Files.finish(f, n)
      let split = keeps && Hangul.isSplit(n)
      guard out.count < limit, !Rules.leaveName(n), split || Rules.ext(n) == "zip" else { return }
      let p = f + "/" + n
      if kept.contains(Hangul.joined(p)) { return }
      if split || (Zip.broken(p) ?? 0) > 0 { out.append(p) }
    } }
    return out
  }
  /// 깨지는 파일에 빨간 점을 붙인다. 지켜보기 시작한 때(live)보다 뒤에 생긴 파일은 곧 이름을 고칠 것이라 1분 뒤에도 그대로면 붙인다.
  /// 멈춰 있던 동안 생긴 파일은 저절로 고치지 않으니 바로 붙인다. 남은 것이 있으면 true
  public static func dots(_ bad: [String], live: Int) -> Bool {
    let now = Int(Date().timeIntervalSince1970)
    var later = false
    for p in bad where !Tag.set(p) { let a = Files.arrived(p); if a >= live, now - a < 60 { later = true } else { Tag.put(p) } }
    return later
  }
  /// 이제 괜찮은 파일에서 점을 뗀다. all이면 모두 뗀다
  public func cleanDots(all: Bool = false) {
    for r in roots { Files.walk(r, deep: true, skip: skip) { f, n in
      let p = f + "/" + n
      if Tag.on(p), all || !Check.look(p).bad { Tag.take(p) }
    } }
  }
  /// 쓰는 사람이 모두 고치기를 눌렀을 때. 못 고친 파일과 까닭을 돌려준다. 몇 번을 눌러도 매번 다시 해 본다
  @discardableResult public func fixAll() -> [String: Stuck] {
    q.sync {
      var out: [String: Stuck] = [:]
      for r in roots { Files.walk(r, deep: true, skip: skip) { f, n in
        let p = Hangul.joined(f + "/" + n)
        if self.kept.contains(p) { return }
        let x = Files.fixName(folder: f, name: n, press: true)
        if case .fixed(let c) = x { self.onFix?(c) } else if let s = Stuck(x, f + "/" + n) { out[p] = s }
        guard Rules.ext(n) == "zip", !Rules.leaveName(n) else { return }
        let z = Zip.press(f + "/" + Hangul.joined(n))
        if z.fixed > 0 { self.onZip?(p, z.fixed) } else if out[p] == nil, let s = z.stuck { out[p] = s }
      } }
      return out
    }
  }
}
