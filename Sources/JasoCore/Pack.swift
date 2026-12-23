import Foundation
import zlib

/// 고른 파일을 윈도우에서 그대로 풀리는 zip 하나로 묶는다. 원본은 읽기만 한다.
public enum Pack {
  /// left: 바로가기처럼 묶을 수 없어 뺀 것의 수
  public enum Outcome: Equatable { case made(String, left: Int), failed(String) }
  struct Item { let path: String, name: String, dir: Bool, size: Int, time: Int, mode: UInt32 }
  struct Stop: Error { let why: String }

  /// 윈도우에서 쓸 수 있는 이름. 맥에서는 되지만 윈도우에서 안 되는 글자는 밑줄로 바꾼다
  static func safe(_ n: String) -> String {
    var v = Array(Hangul.joined(n).unicodeScalars).map { $0.value < 32 || "\\/:*?\"<>|".unicodeScalars.contains($0) ? Unicode.Scalar("_") : $0 }
    while let l = v.last, l == "." || l == " " { v.removeLast() }
    var s = String.UnicodeScalarView(); s.append(contentsOf: v)
    return v.isEmpty ? "_" : String(s)
  }
  /// 맥에서만 쓰는 파일
  static func macOnly(_ n: String) -> Bool { n == ".DS_Store" || n == ".localized" || n == "__MACOSX" || n == "Icon\r" || n.hasPrefix("._") }
  static func split(_ n: String) -> (String, String) {
    guard let i = n.lastIndex(of: "."), i != n.startIndex else { return (n, "") }
    return (String(n[..<i]), String(n[i...]))
  }

  static func gather(_ paths: [String]) -> (items: [Item], left: Int) {
    var used = Set<String>(), out: [Item] = [], left = 0
    /// 윈도우는 대문자와 소문자를 같은 이름으로 본다. 겹치면 뒤에 번호를 붙인다
    func free(_ folder: String, _ n: String) -> String {
      let (b, e) = split(safe(n))
      var t = folder + b + e, i = 2
      while !used.insert(t.lowercased()).inserted { t = folder + b + " \(i)" + e; i += 1 }
      return t
    }
    func add(_ p: String, _ folder: String) {
      let n = Files.realName(p) ?? (p as NSString).lastPathComponent
      if macOnly(n) { return }
      var s = stat()
      guard (folder.isEmpty ? stat(p, &s) : lstat(p, &s)) == 0 else { left += 1; return } // 직접 고른 바로가기만 따라간다
      let kind = s.st_mode & S_IFMT
      if kind == S_IFDIR {
        let t = free(folder, n) + "/"
        out.append(Item(path: p, name: t, dir: true, size: 0, time: s.st_mtimespec.tv_sec, mode: 0o755))
        guard let l = Files.list(p) else { left += 1; return }
        for x in l.map(\.name).sorted() { add(p + "/" + x, t) }
      } else if kind == S_IFREG {
        out.append(Item(path: p, name: free(folder, n), dir: false, size: Int(s.st_size), time: s.st_mtimespec.tv_sec, mode: 0o644))
      } else { left += 1 }
    }
    for p in paths { add(p, "") }
    return (out, left)
  }

  /// 크롬, 팀즈, 맥 메일 앱은 전송하면서 압축 파일 이름도 다시 풀어 버린다. 그래서 한글 이름 대신 files-1224처럼 짓고, 원래 영어 이름이면 그대로 쓴다
  static func title(_ i: Item) -> String {
    let n = i.dir ? String(i.name.dropLast()) : split(i.name).0
    return n.utf8.allSatisfy { $0 < 128 } ? n : today()
  }
  static func today() -> String {
    var s = time(nil), m = tm()
    localtime_r(&s, &m)
    return String(format: "files-%02d%02d", m.tm_mon + 1, m.tm_mday)
  }

  /// 첫 파일 옆에 만든다. USB 메모리거나 그 폴더에 쓸 수 없으면 다운로드 폴더에 만든다
  public static func make(_ paths: [String], spare: String = NSHomeDirectory() + "/Downloads") -> Outcome {
    let (items, left) = gather(paths)
    guard items.contains(where: { !$0.dir }) else { return .failed("압축할 파일이 없어요.") }
    if items.count > 65000 || items.reduce(0, { $0 + $1.size }) > 4_000_000_000 { return .failed("4GB보다 크거나 파일이 65,000개가 넘어서 압축할 수 없어요. 나누어 전송해 주세요.") }
    let base = paths.count == 1 ? title(items[0]) : today()
    var fd: Int32 = -1, folder = "", tmp = ""
    let beside = (paths[0] as NSString).deletingLastPathComponent
    for f in Files.disk(beside) == .keeps ? [beside, spare] : [spare, beside] { // USB에 만들면 압축 이름이 또 풀어져 보인다
      folder = f; tmp = f + "/." + UUID().uuidString + ".jaso.tmp"
      fd = open(tmp, O_CREAT | O_EXCL | O_RDWR, 0o644)
      if fd >= 0 { break }
    }
    guard fd >= 0 else { return .failed("이 폴더에는 만들 수 없어요.") }
    var kept = false
    defer { close(fd); if !kept { unlink(tmp) } }
    do {
      try write(items, fd)
      guard fsync(fd) == 0 else { throw Stop(why: "디스크에 쓰지 못했어요.") }
      // 옮기기 전에 다시 읽어 확인한다
      let h = try FileHandle(forReadingFrom: URL(fileURLWithPath: tmp))
      defer { try? h.close() }
      guard let b = try Zip.book(h), b.entries.map(\.name) == items.map({ Data($0.name.utf8) }) else { throw Stop(why: "만든 압축 파일이 온전하지 않아 지웠어요. 다시 해 주세요.") }
      var i = 1
      while true {
        let to = folder + "/" + base + (i == 1 ? "" : "-\(i)") + ".zip"
        if renamex_np(tmp, to, UInt32(RENAME_EXCL)) == 0 { kept = true; return .made(to, left: left) }
        if errno == ENOTSUP { // 덮어쓰지 않고 옮기기를 못 하는 디스크
          var s = stat()
          if lstat(to, &s) != 0, rename(tmp, to) == 0 { kept = true; return .made(to, left: left) }
        } else if errno != EEXIST { throw Stop(why: "이 폴더에는 만들 수 없어요.") }
        i += 1
        if i > 999 { throw Stop(why: "같은 이름의 압축 파일이 너무 많아요.") }
      }
    } catch let e as Stop { return .failed(e.why) } catch { return .failed("압축 파일을 만들지 못했어요.") }
  }

  private static func write(_ items: [Item], _ fd: Int32) throws {
    let size = 1 << 18
    var pos: UInt64 = 0, book = Data()
    let inn = UnsafeMutablePointer<UInt8>.allocate(capacity: size), out = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
    var z = z_stream()
    guard deflateInit2_(&z, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Stop(why: "압축 파일을 만들지 못했어요.") }
    defer { deflateEnd(&z); inn.deallocate(); out.deallocate() }
    func put(_ p: UnsafeRawPointer, _ n: Int) throws {
      var done = 0
      while done < n {
        let k = Darwin.write(fd, p + done, n - done)
        if k < 0 { if errno == EINTR { continue }; throw Stop(why: errno == ENOSPC ? "디스크의 저장 공간이 부족해요." : "디스크에 쓰지 못했어요.") }
        done += k
      }
      pos += UInt64(n)
    }
    func put(_ d: Data) throws { try d.withUnsafeBytes { try put($0.baseAddress!, d.count) } }
    for it in items {
      let name = Data(it.name.utf8), at = pos, method = it.dir || it.size == 0 ? 0 : 8
      let (day, clock) = dos(it.time)
      func common(_ c: UInt32, _ packed: UInt64, _ real: UInt64) -> Data {
        Zip.p16(20) + Zip.p16(0x800) + Zip.p16(method) + Zip.p16(clock) + Zip.p16(day) + Zip.p32(UInt64(c)) + Zip.p32(packed) + Zip.p32(real) + Zip.p16(name.count) + Zip.p16(0)
      }
      try put(Data([0x50, 0x4b, 3, 4]) + common(0, 0, 0) + name)
      var sum = crc32(0, nil, 0), real: UInt64 = 0
      let start = pos
      if method == 8 {
        let f = open(it.path, O_RDONLY)
        let shown = (it.name as NSString).lastPathComponent
        guard f >= 0 else { throw Stop(why: "\(shown) 파일을 읽을 수 없어요.") }
        defer { close(f) }
        deflateReset(&z)
        var end = false
        while !end {
          let n = Darwin.read(f, inn, size)
          if n < 0 { if errno == EINTR { continue }; throw Stop(why: "\(shown) 파일을 읽을 수 없어요.") }
          end = n == 0
          sum = crc32(sum, inn, UInt32(n)); real += UInt64(n)
          z.next_in = inn; z.avail_in = UInt32(n)
          repeat {
            z.next_out = out; z.avail_out = UInt32(size)
            guard deflate(&z, end ? Z_FINISH : Z_NO_FLUSH) != Z_STREAM_ERROR else { throw Stop(why: "압축 파일을 만들지 못했어요.") }
            try put(out, size - Int(z.avail_out))
          } while z.avail_out == 0
          if pos > 0xFFFF_0000 || real > 0xFFFF_0000 { throw Stop(why: "4GB보다 커서 압축할 수 없어요. 나누어 전송해 주세요.") }
        }
        let fix = Zip.p32(UInt64(sum)) + Zip.p32(pos - start) + Zip.p32(real)
        guard fix.withUnsafeBytes({ pwrite(fd, $0.baseAddress, 12, off_t(at) + 14) }) == 12 else { throw Stop(why: "디스크에 쓰지 못했어요.") }
      }
      let mode = UInt64((it.dir ? 0o040000 : 0o100000) | it.mode) << 16 | (it.dir ? 0x10 : 0)
      book += Data([0x50, 0x4b, 1, 2]) + Zip.p16(0x0314) + common(UInt32(sum), pos - start, real) + Zip.p16(0) + Zip.p16(0) + Zip.p16(0) + Zip.p32(mode) + Zip.p32(at) + name
    }
    let start = pos
    try put(book)
    try put(Data([0x50, 0x4b, 5, 6]) + Zip.p32(0) + Zip.p16(items.count) + Zip.p16(items.count) + Zip.p32(UInt64(book.count)) + Zip.p32(start) + Zip.p16(0))
  }
  /// zip이 쓰는 날짜와 시각(2초 단위, 1980년부터)
  static func dos(_ t: Int) -> (Int, Int) {
    var s = time_t(t), m = tm()
    localtime_r(&s, &m)
    if m.tm_year < 80 { return (1 << 5 | 1, 0) }
    return (Int(min(m.tm_year - 80, 127)) << 9 | Int(m.tm_mon + 1) << 5 | Int(m.tm_mday), Int(m.tm_hour) << 11 | Int(m.tm_min) << 5 | Int(m.tm_sec / 2))
  }
}
