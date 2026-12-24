import Foundation

/// 맥이 만든 zip은 안에 든 한글 이름에 UTF-8 표시를 하지 않아 윈도우에서 깨진다. 내용은 그대로 옮기고 이름만 고친다.
public enum ZipResult: Equatable { case fixed(Int), fine, notOurs, failed(String) }

public enum Zip {
  struct Entry { var flags: UInt16; var name: Data; var offset: UInt64; var raw: Data; var nameLen: Int }
  struct Book { var entries: [Entry]; var start: UInt64; var end: Data }
  static func u16(_ d: Data, _ i: Int) -> UInt16 { UInt16(d[d.startIndex + i]) | UInt16(d[d.startIndex + i + 1]) << 8 }
  static func u32(_ d: Data, _ i: Int) -> UInt32 { UInt32(u16(d, i)) | UInt32(u16(d, i + 2)) << 16 }
  static func p16(_ v: Int) -> Data { Data([UInt8(v & 255), UInt8(v >> 8 & 255)]) }
  static func p32(_ v: UInt64) -> Data { Data((0..<4).map { UInt8(v >> (8 * UInt64($0)) & 255) }) }
  static func read(_ h: FileHandle, _ at: UInt64, _ n: Int) throws -> Data {
    try h.seek(toOffset: at)
    let d = try h.read(upToCount: n) ?? Data()
    if d.count != n { throw CocoaError(.fileReadCorruptFile) }
    return d
  }

  /// all이 아니면 영어 이름은 확인만 하고 담지 않는다. 파일이 만 개 넘게 든 압축도 메모리를 거의 안 쓴다
  static func book(_ h: FileHandle, all: Bool = true) throws -> Book? {
    let size = try h.seekToEnd()
    guard size >= 22, size < 0xFFFF_FFFF else { return nil }
    let n = Int(min(size, 65557)), tail = try read(h, size - UInt64(n), n)
    var i = n - 22
    while i >= 0, !(u32(tail, i) == 0x0605_4b50 && Int(u16(tail, i + 20)) == n - i - 22) { i -= 1 }
    guard i >= 0 else { return nil }
    let end = tail.subdata(in: tail.startIndex + i..<tail.endIndex)
    let count = Int(u16(end, 10)), len = Int(u32(end, 12)), start = UInt64(u32(end, 16))
    guard u16(end, 4) == 0, count == Int(u16(end, 8)), count > 0, count != 0xFFFF, len < 64 << 20,
          start + UInt64(len) == size - UInt64(n - i) else { return nil }
    let cd = try read(h, start, len)
    var out: [Entry] = [], o = 0
    for _ in 0..<count {
      guard o + 46 <= cd.count, u32(cd, o) == 0x0201_4b50 else { return nil }
      let nl = Int(u16(cd, o + 28)), one = 46 + nl + Int(u16(cd, o + 30)) + Int(u16(cd, o + 32))
      guard o + one <= cd.count, u32(cd, o + 20) != 0xFFFF_FFFF, u32(cd, o + 24) != 0xFFFF_FFFF, u32(cd, o + 42) != 0xFFFF_FFFF else { return nil }
      if all || cd[(cd.startIndex + o + 46)..<(cd.startIndex + o + 46 + nl)].contains(where: { $0 > 127 }) {
        let raw = cd.subdata(in: o..<o + one)
        out.append(Entry(flags: u16(raw, 8), name: raw.subdata(in: 46..<46 + nl), offset: UInt64(u32(raw, 42)), raw: raw, nameLen: nl))
      }
      o += one
    }
    return o == cd.count ? Book(entries: out, start: start, end: end) : nil
  }

  /// 고친 이름. 우리가 손댈 압축이 아니면 nil
  static func plan(_ b: Book) -> [Data]? {
    var out: [Data] = [], hangul = false
    for e in b.entries {
      guard e.name.contains(where: { $0 > 127 }) else { out.append(e.name); continue }
      guard let s = String(data: e.name, encoding: .utf8) else { return nil } // 윈도우에서 만든 옛 압축
      var x = 46 + e.nameLen; let stop = x + Int(u16(e.raw, 30))
      while x + 4 <= stop { if u16(e.raw, x) == 0x7075 { return nil }; x += 4 + Int(u16(e.raw, x + 2)) }
      if Hangul.hasHangul(s) { hangul = true }
      out.append(Data(Hangul.joined(s).utf8))
    }
    return hangul && Set(out).count == Set(b.entries.map(\.name)).count ? out : nil
  }

  static func count(_ b: Book, _ names: [Data]) -> Int {
    zip(b.entries, names).filter { e, n in e.name.contains { $0 > 127 } && (e.flags & 0x800 == 0 || e.name != n) }.count
  }
  /// 윈도우에서 깨질 이름 수. 우리가 볼 수 없는 압축이면 nil
  public static func broken(_ path: String) -> Int? { autoreleasepool { damaged(path) } }
  private static func damaged(_ path: String) -> Int? {
    var s = stat()
    guard lstat(path, &s) == 0, !Files.away(s), let h = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return nil }
    defer { try? h.close() }
    guard let b = try? book(h, all: false), let names = plan(b) else { return nil }
    // 맥이 끼워 넣는 딸린 파일(._)은 받는 사람이 볼 파일이 아니라서 빼고 센다
    let own = b.entries.indices.filter { !(String(decoding: names[$0], as: UTF8.self).split(separator: "/").last ?? "").hasPrefix("._") }
    let n = own.filter { i in b.entries[i].name.contains { $0 > 127 } && (b.entries[i].flags & 0x800 == 0 || b.entries[i].name != names[i]) }.count
    return n > 0 ? n : count(b, names)
  }

  /// 안에 든 이름을 읽을 수 있는 압축인가. 망가졌거나 4GB가 넘거나 인터넷에만 있으면 아니다
  static func readable(_ path: String) -> Bool {
    var s = stat()
    guard lstat(path, &s) == 0, !Files.away(s), let h = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return false }
    defer { try? h.close() }
    return ((try? book(h, all: false)) ?? nil) != nil
  }

  /// 쓰는 사람이 고치기를 눌렀을 때. 못 고치면 까닭을 돌려준다
  static func press(_ path: String) -> (fixed: Int, stuck: Stuck?) {
    let folder = (path as NSString).deletingLastPathComponent
    var r = fix(path)
    if case .failed = r, access(folder, W_OK) != 0 { r = Files.opened([folder]) { fix(path) } }
    if case .fixed(let n) = r { return (n, nil) }
    guard (broken(path) ?? 0) > 0 else { return (0, nil) }
    if case .failed = r { let s = Stuck(access(folder, W_OK) == 0 ? 0 : errno, path); if case .other = s { return (0, .zip) }; return (0, s) }
    return (0, .zip)
  }

  public static func fix(_ path: String) -> ZipResult {
    var before = stat()
    guard lstat(path, &before) == 0, before.st_mode & S_IFMT == S_IFREG, !Files.away(before), before.st_nlink == 1 else { return .notOurs }
    guard before.st_flags & Files.shut == 0 else { return .failed("잠긴 파일") } // 잠금까지 옮겨 적으면 임시 파일을 지울 수 없다
    let tmp = (path as NSString).deletingLastPathComponent + "/." + UUID().uuidString + ".jaso.tmp"
    var made = false
    defer { if made { unlink(tmp) } }
    do {
      let h = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
      defer { try? h.close() }
      guard let b = try book(h), let names = plan(b) else { return .notOurs }
      let changed = count(b, names)
      if changed == 0 { return .fine }
      let order = b.entries.indices.sorted { b.entries[$0].offset < b.entries[$1].offset }
      guard b.entries[order[0]].offset == 0 else { return .notOurs }
      guard FileManager.default.createFile(atPath: tmp, contents: nil, attributes: [.posixPermissions: 0o600]), let w = FileHandle(forWritingAtPath: tmp) else { return .failed("새 파일을 만들지 못함") }
      made = true
      defer { try? w.close() }
      var at: [Int: UInt64] = [:], pos: UInt64 = 0
      func put(_ d: Data) throws { try w.write(contentsOf: d); pos += UInt64(d.count) }
      for (k, i) in order.enumerated() {
        let e = b.entries[i], next = k + 1 < order.count ? b.entries[order[k + 1]].offset : b.start
        let head = try read(h, e.offset, 30), nl = Int(u16(head, 26))
        guard u32(head, 0) == 0x0403_4b50, try read(h, e.offset + 30, nl) == e.name else { return .notOurs }
        at[i] = pos
        let flag = Int(u16(head, 6)) | (names[i].contains { $0 > 127 } ? 0x800 : 0)
        try put(head.subdata(in: 0..<6) + p16(flag) + head.subdata(in: 8..<26) + p16(names[i].count) + head.subdata(in: 28..<30) + names[i])
        var from = e.offset + 30 + UInt64(nl)
        while from < next {
          let n = Int(min(next - from, 1 << 20))
          try autoreleasepool { try put(try read(h, from, n)) }
          from += UInt64(n)
        }
      }
      let start = pos
      for (i, e) in b.entries.enumerated() {
        let r = e.raw, flag = Int(e.flags) | (names[i].contains { $0 > 127 } ? 0x800 : 0)
        try put(r.subdata(in: 0..<8) + p16(flag) + r.subdata(in: 10..<28) + p16(names[i].count) + r.subdata(in: 30..<42) + p32(at[i]!) + names[i] + r.subdata(in: 46 + e.nameLen..<r.count))
      }
      let len = pos - start
      try put(b.end.subdata(in: 0..<12) + p32(len) + p32(start) + b.end.subdata(in: 20..<b.end.count))
      try w.synchronize()
      // 바꿔치기 전에 새 압축을 다시 읽어 확인한다
      let c = try FileHandle(forReadingFrom: URL(fileURLWithPath: tmp))
      defer { try? c.close() }
      guard let nb = try book(c), nb.entries.map(\.name) == names else { return .failed("새 압축 확인 실패") }
      for e in nb.entries where try u32(read(c, e.offset, 4), 0) != 0x0403_4b50 || read(c, e.offset + 30, e.nameLen) != e.name { return .failed("새 압축 확인 실패") }
      guard copyfile(path, tmp, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0 else { return .failed("파일 정보를 옮기지 못함") }
      var now = stat()
      guard lstat(path, &now) == 0, now.st_ino == before.st_ino, now.st_size == before.st_size,
            now.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec, now.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec else { return .failed("그사이 파일이 바뀜") }
      guard rename(tmp, path) == 0 else { return .failed("바꾸지 못함") }
      made = false
      return .fixed(changed)
    } catch { return .failed(error.localizedDescription) }
  }

  /// 인터넷에서 받은 압축은 건드리지 않는다
  public static func isDownloaded(_ path: String) -> Bool { getxattr(path, "com.apple.metadata:kMDItemWhereFroms", nil, 0, 0, XATTR_NOFOLLOW) > 0 }
}
