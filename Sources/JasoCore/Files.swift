import Foundation

public struct Change: Codable, Equatable {
  public let id: UUID, folder: String, before: String, after: String, date: Date
  public var path: String { folder + "/" + after }
}

public enum Rules {
  /// 안쪽을 건드리면 안 되는 묶음
  static let sealed: Set<String> = ["app", "framework", "bundle", "plugin", "kext", "appex", "xpc", "photoslibrary", "photolibrary", "aplibrary", "musiclibrary", "tvlibrary", "imovielibrary", "theater", "fcpbundle", "logicx", "band", "sparsebundle", "backupbundle", "pkg", "mpkg", "xcarchive", "pages", "numbers", "key", "rtfd", "download", "lrdata", "lrlibrary", "cocatalog"]
  static let unfinished: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload", half]
  /// 원드라이브에서 이름을 바꿀 때 잠깐 거치는 이름의 끝
  static let half = "jaso-tmp"
  static func ext(_ n: String) -> String { (n as NSString).pathExtension.lowercased() }
  /// 이름을 그대로 둘 것: 숨김 파일, 오피스가 잠깐 만드는 파일, 받는 중인 파일
  public static func leaveName(_ n: String) -> Bool { n.hasPrefix(".") || n.hasPrefix("~") || unfinished.contains(ext(n)) }
  /// 안으로 들어가지 않을 폴더
  public static func leaveInside(_ n: String) -> Bool { n.hasPrefix(".") || n == "node_modules" || sealed.contains(ext(n)) }
}

public enum Fix: Equatable { case fixed(Change), nothing, taken, failed(Int32) }

/// 고치기를 눌렀는데도 못 고친 까닭
public enum Stuck: Codable, Equatable {
  case taken       // 합친 이름의 파일이 이미 있다
  case file        // Finder에서 잠근 파일
  case folder      // Finder에서 잠근 폴더 안에 있다
  case right       // 다른 사람 것이거나 권한이 없다
  case disk        // 읽기만 되는 디스크
  case zip         // 압축을 새로 쓰지 못했다
  case other(Int32)
  init?(_ f: Fix, _ path: String) {
    switch f { case .fixed, .nothing: return nil; case .taken: self = .taken; case .failed(let e): self.init(e, path) }
  }
  init(_ e: Int32, _ path: String) {
    func shut(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 && s.st_flags & Files.shut != 0 }
    self = e == EROFS ? .disk : shut(path) ? .file : shut((path as NSString).deletingLastPathComponent) ? .folder : e == EACCES || e == EPERM ? .right : .other(e)
  }
}

public enum Files {
  /// 디스크에 실제로 적힌 이름. 맥은 분리된 이름으로 물어도 합쳐진 파일을 찾아 주므로 꼭 확인해야 한다.
  public static func realName(_ path: String) -> String? {
    var want = attrlist()
    want.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    want.commonattr = attrgroup_t(ATTR_CMN_NAME)
    var buf = [UInt8](repeating: 0, count: 2048)
    guard getattrlist(path, &want, &buf, buf.count, UInt32(FSOPT_NOFOLLOW)) == 0 else { return nil }
    let off = buf.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: Int32.self)) }
    guard off >= 0, 4 + off < buf.count else { return nil }
    return String(cString: Array(buf[(4 + off)...]))
  }

  /// 디스크가 이름을 적는 방식. USB 메모리(exFAT, FAT)는 늘 합쳐 적고 맥이 보여 줄 때만 풀어진다. 옛 맥 디스크(HFS+)는 늘 풀어 적는다. 둘 다 이름을 고칠 수 없다
  enum Disk { case keeps, joins, splits }
  static func disk(_ path: String) -> Disk {
    var s = statfs()
    guard statfs(path, &s) == 0 else { return .keeps }
    let t = withUnsafePointer(to: &s.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) } }
    return t == "exfat" || t == "msdos" ? .joins : t == "hfs" ? .splits : .keeps
  }

  /// 인터넷에만 있고 맥에는 이름만 있는 파일(iCloud, 드라이브). 안을 열면 내려받기가 시작되니 열지 않는다
  static func away(_ s: stat) -> Bool { s.st_flags & UInt32(SF_DATALESS) != 0 }
  /// 원드라이브는 풀어진 이름과 합쳐진 이름을 같다고 보고 서버에 올리지 않는다. 다른 이름을 한 번 거치면 바뀐 줄 안다
  static func detour(_ folder: String) -> Bool { folder.contains("/Library/CloudStorage/OneDrive") }
  /// 거치는 도중에 앱이 꺼졌으면 마저 바꾼다
  static func finish(_ folder: String, _ name: String) {
    if name.hasPrefix("."), name.hasSuffix(".jaso.tmp") { return sweep(folder + "/" + name, name) }
    guard name.hasSuffix("." + Rules.half), detour(folder) || pathconf(folder, _PC_CASE_SENSITIVE) == 1 else { return } // 이름을 한 번 거치는 곳에서만
    renamex_np(folder + "/" + name, folder + "/" + name.dropLast(Rules.half.count + 1), UInt32(RENAME_EXCL))
  }

  /// 이 폴더에 들어왔거나 내용이 바뀐 때. 열어 보거나 태그를 붙인 것은 치지 않는다
  static func arrived(_ path: String) -> Int {
    var s = stat()
    guard lstat(path, &s) == 0 else { return 0 }
    var want = attrlist()
    want.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    want.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
    var buf = [UInt8](repeating: 0, count: 64), added = 0
    if getattrlist(path, &want, &buf, buf.count, UInt32(FSOPT_NOFOLLOW)) == 0 { added = buf.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int.self) } }
    if added <= 0 { added = s.st_ctimespec.tv_sec } // 들어온 때를 적지 않는 디스크
    return max(added, s.st_mtimespec.tv_sec, s.st_birthtimespec.tv_sec)
  }

  static let shut = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)
  /// 쓰기가 꺼진 폴더를 잠깐 켰다가 원래대로 돌려놓는다. 압축을 풀면 이런 폴더가 생기는데, 그 안에서는 이름을 바꿀 수 없다.
  /// 쓰는 사람이 고치기나 되돌리기를 눌렀을 때만 쓴다. 내 폴더만 켜고, Finder에서 잠근 것은 일부러 한 것이라 그대로 둔다
  static func opened<T>(_ dirs: [String], _ work: () -> T) -> T {
    var back: [(Int32, mode_t)] = []
    for d in dirs {
      let f = open(d, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
      if f < 0 { continue }
      var s = stat()
      if fstat(f, &s) == 0, s.st_uid == getuid(), s.st_mode & S_IWUSR == 0, s.st_flags & shut == 0, fchmod(f, s.st_mode & 0o7777 | S_IWUSR) == 0 { back.append((f, s.st_mode & 0o7777)) } else { close(f) }
    }
    defer { for (f, m) in back { fchmod(f, m); close(f) } }
    return work()
  }

  /// press: 쓰는 사람이 고치기를 눌렀나
  public static func fixName(folder: String, name: String, press: Bool = false) -> Fix {
    let f = turn(folder, name)
    guard press, f == .failed(EACCES) || f == .failed(EPERM) else { return f }
    return opened([folder, folder + "/" + name]) { turn(folder, name) }
  }
  private static func turn(_ folder: String, _ name: String) -> Fix {
    guard !Rules.leaveName(name), Hangul.isSplit(name) else { return .nothing }
    let from = folder + "/" + name, after = Hangul.joined(name), to = folder + "/" + after
    guard let real = realName(from), Hangul.isSplit(real), disk(folder) == .keeps else { return .nothing }
    var a = stat(), b = stat()
    guard lstat(from, &a) == 0 else { return .nothing }
    if lstat(to, &b) == 0, a.st_ino != b.st_ino || a.st_dev != b.st_dev { return .taken }
    let mid = to + "." + Rules.half
    if detour(folder), renamex_np(from, mid, UInt32(RENAME_EXCL)) == 0 {
      if rename(mid, to) != 0 { let e = errno; rename(mid, from); return .failed(e) }
    } else if rename(from, to) != 0 { return .failed(errno) }
    // 대소문자를 구분하는 디스크는 두 이름을 같다고 보고 그대로 둔다. 다른 이름을 한 번 거친다
    if let now = realName(to), Hangul.isSplit(now), renamex_np(to, mid, UInt32(RENAME_EXCL)) == 0, rename(mid, to) != 0 { let e = errno; rename(mid, from); return .failed(e) }
    guard let now = realName(to), !Hangul.isSplit(now) else { return .nothing } // 합쳐 적지 못하는 디스크
    Tag.take(to)
    return .fixed(Change(id: UUID(), folder: folder, before: real, after: after, date: Date()))
  }

  public static func putBack(_ c: Change) -> Bool {
    let to = c.folder + "/" + c.before
    return rename(c.path, to) == 0 || (errno == EACCES && opened([c.folder, c.path]) { rename(c.path, to) == 0 })
  }

  public static func list(_ folder: String) -> [(name: String, isDir: Bool)]? {
    guard let d = opendir(folder) else { return nil }
    defer { closedir(d) }
    var out: [(String, Bool)] = []
    while let e = readdir(d) {
      let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) } }
      if n != "." && n != ".." { out.append((n, e.pointee.d_type == DT_DIR)) }
    }
    return out
  }

  /// 압축을 고치거나 만드는 도중에 갑자기 꺼지면 숨은 파일이 남는다. 우리가 붙인 이름 꼴이고 한 시간 넘게 그대로인 것만 지운다
  static func sweep(_ path: String, _ name: String) {
    var s = stat()
    guard UUID(uuidString: String(name.dropFirst().dropLast(9))) != nil, lstat(path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, time(nil) - s.st_mtimespec.tv_sec > 3600 else { return }
    unlink(path)
  }

  /// 폴더 안의 이름을 하나씩 넘겨준다. 다른 디스크와 바로가기 안으로는 가지 않는다.
  public static func walk(_ folder: String, deep: Bool, skip: Set<String> = [], limit: Int = .max, _ visit: (_ folder: String, _ name: String) -> Void) {
    var top = stat()
    guard lstat(folder, &top) == 0, !away(top) else { return }
    var stack = [folder], seen = 0
    while let f = stack.popLast() {
      let more = autoreleasepool { () -> Bool in // 폴더 하나를 볼 때마다 쓴 메모리를 비운다
        for (n, isDir) in list(f) ?? [] {
          visit(f, n)
          seen += 1
          if seen >= limit { return false }
          guard deep, isDir, !Rules.leaveInside(n) else { continue }
          let p = f + "/" + n
          var s = stat()
          if skip.contains(p) || lstat(p, &s) != 0 || s.st_dev != top.st_dev || away(s) { continue }
          stack.append(p)
        }
        return true
      }
      if !more { return }
    }
  }
}
