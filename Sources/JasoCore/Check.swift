import Foundation

/// 이대로 보내도 되는지
public enum Verdict: Codable, Equatable {
  case ok            // 한글 이름이 온전하다
  case name          // 이름이 풀어져 있다
  case zip(Int)      // 압축 안에 깨지는 이름이 있다
  case inside(Int)   // 폴더 안에 이름이 풀어진 파일이 있다
  case plain         // 한글이 없어서 깨질 것이 없다
  case packed        // 7z, rar, 알집이나 망가진 zip처럼 안의 이름을 볼 수 없는 압축
  case usb           // USB 메모리에 있다. 꽂으면 괜찮지만 메일로 보내면 이름이 풀어질 수 있다
  case old           // 이름을 늘 풀어 적는 옛 맥 디스크에 있다
  case unknown       // 읽을 수 없거나 너무 많아 다 보지 못했다
  public var bad: Bool { switch self { case .name, .zip, .inside: return true; default: return false } }
}

public enum Check {
  public static func look(_ path: String, limit: Int = 20000) -> Verdict {
    guard let real = Files.realName(path) else { return .unknown }
    if Rules.leaveName(real) { return .plain }
    let disk = Files.disk(path)
    if Hangul.isSplit(real) { return disk == .keeps ? .name : disk == .joins ? .usb : .old }
    if Rules.ext(real) == "zip" {
      if let n = Zip.broken(path) { if n > 0 { return .zip(n) } } else if !Zip.readable(path) { return .packed }
    }
    if ["7z", "rar", "alz", "egg", "tar", "tgz"].contains(Rules.ext(real)) { return .packed }
    var s = stat()
    if lstat(path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, !Rules.leaveInside(real) {
      if Files.away(s) { return .unknown }
      var seen = 0, n = 0
      Files.walk(path, deep: true, limit: limit) { _, x in seen += 1; if !Rules.leaveName(x), Hangul.isSplit(x) { n += 1 } }
      if n > 0 { return disk == .keeps ? .inside(n) : disk == .joins ? .usb : .old }
      if seen >= limit { return .unknown }
    }
    return Hangul.hasHangul(real) ? .ok : .plain
  }

  /// 윈도우에서 보이는 모습: 견적서 → ㄱㅕㄴㅈㅓㄱㅅㅓ
  public static func onWindows(_ name: String) -> String {
    let l = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"), v = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"), t = Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
    var out = ""
    for u in Hangul.joined(name).unicodeScalars {
      guard (0xAC00...0xD7A3).contains(u.value) else { out.unicodeScalars.append(u); continue }
      let i = Int(u.value - 0xAC00)
      out.append(l[i / 588]); out.append(v[i % 588 / 28]); if i % 28 > 0 { out.append(t[i % 28 - 1]) }
    }
    return out
  }

  /// 고친다. 이름, 폴더 안 이름, 압축 안 이름까지
  @discardableResult public static func repair(_ path: String, stuck: (String, Stuck) -> Void = { _, _ in }, _ done: (Change) -> Void = { _ in }) -> Verdict {
    var p = path
    @discardableResult func name(_ folder: String, _ n: String) -> Change? {
      let f = Files.fixName(folder: folder, name: n, press: true)
      if case .fixed(let c) = f { done(c); return c }
      if let s = Stuck(f, folder + "/" + n) { stuck(Hangul.joined(folder + "/" + n), s) }
      return nil
    }
    if let real = Files.realName(path), let c = name((path as NSString).deletingLastPathComponent, real) { p = c.path }
    if case .zip = look(p), let s = Zip.press(p).stuck { stuck(Hangul.joined(p), s) }
    if case .inside = look(p) { Files.walk(p, deep: true) { name($0, $1) } }
    return look(p)
  }
}
