import Foundation
import JasoCore

/// 창 한 줄
struct Row: Codable, Equatable, Identifiable {
  let path: String, verdict: Verdict
  var id: String { path }
  var name: String { Hangul.joined((path as NSString).lastPathComponent) }
  init(_ p: String) { path = p; verdict = Check.look(p) }
}
/// 설정에 보이는 폴더 한 줄. own은 쓰는 사람이 직접 더한 폴더
struct Spot: Codable, Equatable, Identifiable {
  let path: String, on: Bool, own: Bool, blocked: Bool
  var id: String { path }
  var name: String { Spot.name(path) }
  static let usual = ["Desktop", "Documents", "Downloads"].map { NSHomeDirectory() + "/" + $0 }
  static func name(_ p: String) -> String {
    if p == NSHomeDirectory() { return "홈 폴더 전체" }
    if let i = usual.firstIndex(of: p) { return ["데스크탑", "문서", "다운로드"][i] }
    return Hangul.joined(FileManager.default.displayName(atPath: p))
  }
}
/// 메뉴 막대 쪽이 창에 알려 주는 것
struct Sight: Codable, Equatable {
  var bad: [Row] = [], count = 0, asked: [Row] = [], made: [Row] = [], fixed: [Row] = []
  var paused = false, packing = false, note: String?
  /// 고치기를 눌렀는데 못 고친 파일과 까닭
  var stuck: [String: Stuck] = [:]
  func why(_ r: Row) -> Stuck? {
    guard r.verdict.bad, !stuck.isEmpty else { return nil }
    let p = Hangul.joined(r.path)
    if let s = stuck[p] { return s }
    if case .inside = r.verdict { return stuck.first { $0.key.hasPrefix(p + "/") }?.value }
    return nil
  }
  var spots: [Spot] = [], dots = true, color = 6, zips = true, login = false, kept = 0
  var version = "", updates = false, auto = true
  /// 앞으로 나올 창과 그 순번. 순번이 바뀌면 앞으로 나온다
  var page = "check", turn = 0
  var watching: String { let on = spots.filter(\.on).map(\.name); return on.count > 3 ? "\(on.prefix(2).joined(separator: ", ")) 말고도 \(on.count - 2)곳" : on.joined(separator: ", ") }
}
/// 창에서 누른 것
struct Ask: Codable { var what: String, paths: [String] = [], on = false }

/// 줄마다 JSON 하나씩 읽는다
func lines(_ h: FileHandle, end: @escaping () -> Void = {}, _ got: @escaping (Data) -> Void) {
  var rest = Data()
  h.readabilityHandler = { h in
    let d = h.availableData
    if d.isEmpty { h.readabilityHandler = nil; end(); return }
    rest.append(d)
    while let i = rest.firstIndex(of: 10) { got(Data(rest[rest.startIndex..<i])); rest = Data(rest[(i + 1)...]) }
  }
}
func line<T: Encodable>(_ v: T) -> Data { ((try? JSONEncoder().encode(v)) ?? Data()) + [10] }
