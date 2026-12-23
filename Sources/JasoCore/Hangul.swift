import Foundation

/// 풀어진 한글(ㅎㅏㄴ)을 한 글자(한)로 합친다. 한글이 아닌 글자는 건드리지 않는다.
public enum Hangul {
  public static func joined(_ s: String) -> String {
    var out: [UInt32] = []
    for u in s.unicodeScalars {
      let v = u.value
      if let last = out.last {
        if (0x1161...0x1175).contains(v), (0x1100...0x1112).contains(last) {
          out[out.count - 1] = 0xAC00 + ((last - 0x1100) * 21 + (v - 0x1161)) * 28
          continue
        }
        if (0x11A8...0x11C2).contains(v), (0xAC00...0xD7A3).contains(last), (last - 0xAC00) % 28 == 0 {
          out[out.count - 1] = last + (v - 0x11A7)
          continue
        }
      }
      out.append(v)
    }
    var r = String.UnicodeScalarView()
    for v in out { r.append(Unicode.Scalar(v)!) }
    return String(r)
  }
  public static func isSplit(_ s: String) -> Bool {
    s.unicodeScalars.contains { (0x1161...0x11C2).contains($0.value) } && joined(s).unicodeScalars.count != s.unicodeScalars.count
  }
  static func hasHangul(_ s: String) -> Bool {
    s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x1100...0x11FF).contains($0.value) }
  }
}
