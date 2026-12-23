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
  /// 앱이 막 생긴 파일의 점을 바꾼 기록. 맥은 막 생긴 파일의 알림을 합쳐 보내서, 점만 붙여도 새로 저장한 것처럼 온다
  private static let lock = NSLock()
  private static var touched: [String: (ino: ino_t, mtime: timespec, at: Int)] = [:]
  private static func note(_ p: String) {
    let now = Int(Date().timeIntervalSince1970)
    var s = stat()
    guard now - Files.arrived(p) < 600, lstat(p, &s) == 0 else { return }
    lock.lock(); defer { lock.unlock() }
    if touched.count > 500 { touched = touched.filter { now - $0.value.at < 600 } }
    touched[Hangul.joined(p)] = (s.st_ino, s.st_mtimespec, now)
  }
  /// 이 알림이 앱이 점을 바꿔서 온 것인가. 그 뒤로 다시 저장했으면 아니다
  static func echo(_ p: String) -> Bool {
    lock.lock(); let t = touched[Hangul.joined(p)]; lock.unlock()
    var s = stat()
    guard let t, lstat(p, &s) == 0 else { return false }
    return t.ino == s.st_ino && t.mtime.tv_sec == s.st_mtimespec.tv_sec && t.mtime.tv_nsec == s.st_mtimespec.tv_nsec
  }
  static func write(_ p: String, _ l: [String]) -> Bool {
    note(p)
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
