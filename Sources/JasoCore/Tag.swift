import Foundation

/// 깨지는 파일 이름 옆에 붙이는 빨간 점. Finder가 직접 그리는 태그라서 구글 드라이브 같은 앱의 표시와 자리를 다투지 않는다.
/// 파일 내용과 수정한 날짜는 그대로이고, 쓰는 사람이 붙인 다른 태그는 건드리지 않는다.
public enum Tag {
  public static let name = "이름 깨짐"
  static let key = "com.apple.metadata:_kMDItemUserTags", red = name + "\n6"
  /// 맥 태그의 색 번호. 빨강 6, 주황 7, 노랑 5, 초록 2, 파랑 4, 보라 3, 회색 1. 크기는 Finder가 정해서 바꿀 수 없다
  public static let colors = [6, 7, 5, 2, 4, 3, 1]
  public static var color = 6
  static var mine: String { name + "\n\(color)" }
  static func ours(_ t: String) -> Bool { t == name || t.hasPrefix(name + "\n") }

  /// 붙어 있는 태그. 읽지 못하면 nil이고, 그때는 아무것도 쓰지 않는다
  static func all(_ p: String) -> [String]? {
    let n = getxattr(p, key, nil, 0, 0, XATTR_NOFOLLOW)
    if n < 0 { return errno == ENOATTR ? [] : nil }
    if n == 0 { return [] }
    var b = [UInt8](repeating: 0, count: n)
    guard getxattr(p, key, &b, n, 0, XATTR_NOFOLLOW) == n else { return nil }
    return (try? PropertyListSerialization.propertyList(from: Data(b), format: nil)) as? [String]
  }
  static func write(_ p: String, _ l: [String]) -> Bool {
    if l.isEmpty { return removexattr(p, key, XATTR_NOFOLLOW) == 0 }
    guard let d = try? PropertyListSerialization.data(fromPropertyList: l, format: .binary, options: 0) else { return false }
    return d.withUnsafeBytes { setxattr(p, key, $0.baseAddress, d.count, 0, XATTR_NOFOLLOW) } == 0
  }
  public static func on(_ p: String) -> Bool { all(p)?.contains(where: ours) ?? false }
  /// 지금 고른 색으로 붙어 있나
  static func set(_ p: String) -> Bool { all(p)?.contains(mine) ?? false }
  @discardableResult public static func put(_ p: String) -> Bool {
    guard let l = all(p) else { return false }
    return l.contains(mine) || write(p, l.filter { !ours($0) } + [mine])
  }
  @discardableResult public static func take(_ p: String) -> Bool {
    guard let l = all(p), l.contains(where: ours) else { return false }
    return write(p, l.filter { !ours($0) })
  }
}
