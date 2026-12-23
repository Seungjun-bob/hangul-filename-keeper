import Foundation

/// 메일 원본에서 첨부 파일 이름만 합친다. 맥 메일 앱은 디스크의 이름이 멀쩡해도 보내면서 풀어 적는다.
/// 이름이 적힌 머리글 두 줄(Content-Type, Content-Disposition)만 바꾸고 본문과 첨부 내용은 한 글자도 건드리지 않는다.
public enum MailNames {
  public static func fix(_ raw: Data) -> (data: Data, count: Int) {
    let b = [UInt8](raw)
    var edits: [(Range<Int>, [UInt8])] = [], names = Set<Int>()
    part(b, 0..<b.count, 0, &edits, &names)
    guard !edits.isEmpty else { return (raw, 0) }
    var out = Data(capacity: b.count), at = 0
    for (r, new) in edits.sorted(by: { $0.0.lowerBound < $1.0.lowerBound }) { out.append(contentsOf: b[at..<r.lowerBound]); out.append(contentsOf: new); at = r.upperBound }
    out.append(contentsOf: b[at...])
    return (out, names.count)
  }

  /// 메일 한 덩어리. 머리글을 보고, 여러 덩어리로 나뉘어 있으면 안쪽도 본다. 전달한 메일(message/rfc822)과 서명된 덩어리 안은 두고 온다
  private static func part(_ b: [UInt8], _ r: Range<Int>, _ depth: Int, _ edits: inout [(Range<Int>, [UInt8])], _ names: inout Set<Int>) {
    guard depth < 20 else { return }
    var at = r.lowerBound, fields: [Range<Int>] = []
    while at < r.upperBound {
      let end = line(b, at, r.upperBound)
      if text(b, at..<end).isEmpty { at = end; break }
      if b[at] == 32 || b[at] == 9, let last = fields.popLast() { fields.append(last.lowerBound..<end) } else { fields.append(at..<end) }
      at = end
    }
    var boundary: String?
    for f in fields {
      guard let c = b[f].firstIndex(of: 58) else { continue }
      let key = String(decoding: b[f.lowerBound..<c], as: UTF8.self).lowercased()
      guard key == "content-type" || key == "content-disposition" else { continue }
      let ps = params(Array(b[(c + 1)..<f.upperBound]))
      if key == "content-type", let kind = ps.first?.raw.lowercased() {
        if kind.hasPrefix("multipart/signed") || kind.hasPrefix("multipart/encrypted") { return }
        if kind.hasPrefix("multipart/") { boundary = ps.first { $0.key == "boundary" }.map { plain($0.value) } }
      }
      if let new = rebuilt(ps, String(decoding: b[f.lowerBound...c], as: UTF8.self), crlf: b[f].contains(13)) { edits.append((f, new)); names.insert(r.lowerBound) }
    }
    guard let mark = boundary.map({ "--" + $0 }) else { return }
    var open: Int?
    while at < r.upperBound {
      let end = line(b, at, r.upperBound)
      if b[at] == 45, end - at >= mark.utf8.count { // 붙임표로 시작하는 줄만
        let t = text(b, at..<end)
        if t == mark || t == mark + "--" {
          if let o = open { part(b, o..<at, depth + 1, &edits, &names) }
          open = t == mark ? end : nil
          if open == nil { break }
        }
      }
      at = end
    }
  }
  private static func line(_ b: [UInt8], _ at: Int, _ end: Int) -> Int {
    b.withUnsafeBytes { p in memchr(p.baseAddress! + at, 10, end - at).map { $0 - UnsafeMutableRawPointer(mutating: p.baseAddress!) + 1 } ?? end }
  }
  private static func text(_ b: [UInt8], _ r: Range<Int>) -> String {
    var e = r.upperBound
    while e > r.lowerBound, [10, 13, 32, 9].contains(b[e - 1]) { e -= 1 }
    return String(decoding: b[r.lowerBound..<e], as: UTF8.self)
  }

  private struct Param { var raw: String; var key = "", value: [UInt8] = [] }
  /// 따옴표 안의 ;는 나누지 않는다
  private static func params(_ v: [UInt8]) -> [Param] {
    var all: [[UInt8]] = [[]], quoted = false, skip = false
    for c in v {
      if skip { skip = false } else if c == 92, quoted { skip = true } else if c == 34 { quoted.toggle() } else if c == 59, !quoted { all.append([]); continue }
      all[all.count - 1].append(c)
    }
    return all.map { p in
      var q = Param(raw: text(p, 0..<p.count).trimmingCharacters(in: .whitespacesAndNewlines))
      if let e = p.firstIndex(of: 61) { q.key = String(decoding: p[..<e], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); q.value = Array(p[(e + 1)...]) }
      return q
    }.filter { !$0.raw.isEmpty }
  }
  /// 따옴표와 줄바꿈을 벗긴다
  private static func bare(_ v: [UInt8]) -> [UInt8] {
    var o: [UInt8] = [], skip = false, quoted = false
    for c in v { if skip { o.append(c); skip = false } else if c == 92, quoted { skip = true } else if c == 34 { quoted.toggle() } else if c == 13 || c == 10 { continue } else if !quoted, c == 32 || c == 9 { continue } else { o.append(c) } }
    return o
  }
  private static func plain(_ v: [UInt8]) -> String { String(decoding: bare(v), as: UTF8.self) }

  /// 이름이 풀어져 있을 때만 머리글을 새로 적는다. 읽을 줄 모르는 꼴이면 nil을 돌려주고 그대로 둔다
  private static func rebuilt(_ ps: [Param], _ head: String, crlf: Bool) -> [UInt8]? {
    var out: [String] = [], done = Set<String>(), changed = false
    for p in ps {
      let base = p.key.split(separator: "*").first.map(String.init) ?? ""
      guard base == "name" || base == "filename" else { out.append(p.raw); continue }
      if done.contains(p.key) { continue }
      let star = p.key.contains("*"), same = star ? ps.filter { $0.key.hasPrefix(base + "*") } : [p]
      guard let n = star ? extended(same) : words(p.value) else { return nil }
      same.forEach { done.insert($0.key) }
      guard Hangul.isSplit(n) else { out += same.map(\.raw); continue }
      changed = true
      let good = Hangul.joined(n)
      out += star ? percent(base, good) : [base + "=\"" + encoded(good) + "\""]
    }
    guard changed else { return nil }
    let s = head + " " + out.joined(separator: ";\n\t") + "\n"
    return Array((crlf ? s.replacingOccurrences(of: "\n", with: "\r\n") : s).utf8)
  }
  /// filename*0*=utf-8''%E1%84… 꼴(RFC 2231)
  private static func extended(_ ps: [Param]) -> String? {
    let own = ps.map { p -> (Int, Bool, [UInt8]) in let k = p.key.split(separator: "*", omittingEmptySubsequences: false); return (k.count > 1 ? Int(k[1]) ?? 0 : 0, p.key.hasSuffix("*"), bare(p.value)) }.sorted { $0.0 < $1.0 }
    var bytes: [UInt8] = []
    for (i, (_, pct, v)) in own.enumerated() {
      var v = v[...]
      if i == 0, pct {
        guard let a = v.firstIndex(of: 39), let z = v[(a + 1)...].firstIndex(of: 39), String(decoding: v[..<a], as: UTF8.self).lowercased() == "utf-8" else { return nil }
        v = v[(z + 1)...]
      }
      guard let d = pct ? unhex(Array(v), 37) : Array(v) else { return nil }
      bytes += d
    }
    return String(bytes: bytes, encoding: .utf8)
  }
  private static func unhex(_ v: [UInt8], _ mark: UInt8) -> [UInt8]? {
    var o: [UInt8] = [], i = 0
    while i < v.count {
      if v[i] == mark { guard i + 2 < v.count, let x = UInt8(String(decoding: v[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) else { return nil }; o.append(x); i += 3 } else { o.append(v[i]); i += 1 }
    }
    return o
  }
  /// "=?utf-8?B?…?=" 꼴(RFC 2047)이나 그냥 적은 이름
  private static func words(_ v: [UInt8]) -> String? {
    guard let s = String(bytes: bare(v), encoding: .utf8) else { return nil }
    guard s.contains("=?") else { return s }
    var bytes: [UInt8] = [], rest = s[...]
    while let a = rest.range(of: "=?") {
      let gap = rest[..<a.lowerBound]
      if !gap.allSatisfy({ $0 == " " || $0 == "\t" }) { return nil } // 글자와 섞인 꼴은 손대지 않는다
      let p = rest[a.upperBound...].split(separator: "?", maxSplits: 2, omittingEmptySubsequences: false)
      guard p.count == 3, p[0].lowercased() == "utf-8", let e = p[2].range(of: "?=") else { return nil }
      let t = String(p[2][..<e.lowerBound])
      if p[1].lowercased() == "b" { guard let d = Data(base64Encoded: t) else { return nil }; bytes += d }
      else { guard let d = unhex(Array(t.replacingOccurrences(of: "_", with: " ").utf8), 61) else { return nil }; bytes += d }
      rest = p[2][e.upperBound...]
    }
    guard rest.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
    return String(bytes: bytes, encoding: .utf8)
  }
  /// 글자 중간에서 끊지 않는다
  private static func chunks(_ s: String, _ most: Int, _ size: (Character) -> Int) -> [String] {
    var o = [""], n = 0
    for c in s { let k = size(c); if n + k > most, n > 0 { o.append(""); n = 0 }; o[o.count - 1].append(c); n += k }
    return o
  }
  private static func percent(_ base: String, _ s: String) -> [String] {
    let ok = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
    let p = { (t: String) in t.addingPercentEncoding(withAllowedCharacters: ok)! }
    let c = chunks(s, 54) { p(String($0)).utf8.count }.map(p)
    return c.count == 1 ? ["\(base)*=utf-8''\(c[0])"] : c.enumerated().map { "\(base)*\($0)*=\($0 == 0 ? "utf-8''" : "")\($1)" }
  }
  private static func encoded(_ s: String) -> String { chunks(s, 45) { String($0).utf8.count }.map { "=?utf-8?B?" + Data($0.utf8).base64EncodedString() + "?=" }.joined(separator: "\n ") }
}
