import XCTest
import CoreServices
import CryptoKit
@testable import JasoCore

/// 일부러 곤란하게 만들어 보는 시험. 지킬 것은 세 가지: 앱이 죽지 않는다, 파일이 없어지거나 내용이 바뀌지 않는다, 못 고치면 그대로 둔다
final class HardTests: XCTestCase {
  var d = ""
  override func setUp() { d = NSTemporaryDirectory() + "hard-" + UUID().uuidString; try! FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); d = String(cString: realpath(d, nil)) }
  override func tearDown() { sh("chflags -R nouchg '\(d)'; chmod -R u+rwx '\(d)'; rm -rf '\(d)'") }
  func nfd(_ s: String) -> String { s.decomposedStringWithCanonicalMapping }
  func same(_ a: String, _ b: String) -> Bool { Array(a.unicodeScalars) == Array(b.unicodeScalars) }
  func sh(_ c: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", c]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try! p.run(); p.waitUntilExit() }
  func put(_ p: String, _ t: String = "a") { let f = open(p, O_CREAT | O_WRONLY | O_TRUNC, 0o644); XCTAssertGreaterThanOrEqual(f, 0, p); _ = t.withCString { write(f, $0, strlen($0)) }; close(f) }
  func text(_ p: String) -> String? { try? String(contentsOfFile: p, encoding: .utf8) }
  func names(_ p: String) -> [String] { (Files.list(p) ?? []).map(\.name) }
  func until(_ s: Double = 6, _ ok: () -> Bool) -> Bool { let e = Date() + s; while Date() < e { if ok() { return true }; usleep(20000) }; return ok() }
  func dir(_ p: String) { try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }

  /// 저절로 고칠 때는 잠긴 파일과 쓰기가 꺼진 폴더를 그대로 둔다. 고치기를 누르면 쓰기가 꺼진 폴더는 고치고, 잠근 파일은 까닭을 알려 준다
  func testLockedAndReadOnly() {
    let lock = d + "/" + nfd("잠긴 파일.txt"), box = d + "/box"; put(lock, "내용"); chflags(lock, UInt32(UF_IMMUTABLE)); dir(box); put(box + "/" + nfd("읽기만.txt"), "내용"); chmod(box, 0o555)
    guard case .failed = Files.fixName(folder: d, name: nfd("잠긴 파일.txt")), case .failed = Files.fixName(folder: box, name: nfd("읽기만.txt")) else { return XCTFail() }
    XCTAssertEqual(text(lock), "내용"); XCTAssertEqual(text(box + "/" + nfd("읽기만.txt")), "내용")
    let e = Engine(roots: [d]); XCTAssertEqual(e.bad().count, 2); XCTAssertEqual(e.fixAll(), [lock.precomposedStringWithCanonicalMapping: .file]); XCTAssertEqual(e.bad().count, 1); XCTAssertEqual(mode(box), 0o555); _ = Engine.dots(e.bad(), live: e.live); e.cleanDots(all: true)
    guard case .made(let z, _) = Pack.make([box + "/" + nfd("읽기만.txt")], spare: d) else { return XCTFail() }; XCTAssertTrue(z.hasPrefix(d + "/") && !z.hasPrefix(box)) // 옆에 못 만들면 다른 곳에
  }
  func mode(_ p: String) -> mode_t { var s = stat(); lstat(p, &s); return s.st_mode & 0o7777 }
  /// 압축을 풀면 폴더째 쓰기가 꺼져 있을 때가 있다. 겹쳐 있어도 고치고, 권한과 내용은 그대로여야 한다
  func testReadOnlyFolders() throws {
    let a = d + "/" + nfd("행사 자료"), b = a + "/" + nfd("안쪽"); dir(b); put(a + "/" + nfd("주문.png"), "1"); put(b + "/" + nfd("결제.png"), "2"); chmod(b, 0o500); chmod(a, 0o555)
    let auto = Engine(roots: [d]); auto.start(); usleep(400_000); put(d + "/" + nfd("새 파일.txt")); XCTAssertTrue(until { self.names(self.d).contains { self.same($0, "새 파일.txt") } }); auto.stop()
    XCTAssertEqual(auto.bad().count, 4); XCTAssertEqual(mode(a), 0o555) // 저절로는 권한을 건드리지 않는다
    let e = Engine(roots: [d]); var l: [Change] = []; e.onFix = { l.append($0) }; XCTAssertEqual(e.fixAll(), [:]); XCTAssertEqual(e.bad(), []); XCTAssertEqual(l.count, 4)
    XCTAssertTrue(names(d).contains { same($0, "행사 자료") }); XCTAssertEqual(text(d + "/행사 자료/주문.png"), "1"); XCTAssertEqual(text(d + "/행사 자료/안쪽/결제.png"), "2"); XCTAssertEqual(mode(d + "/행사 자료"), 0o555); XCTAssertEqual(mode(d + "/행사 자료/안쪽"), 0o500)
    for c in l.reversed() { XCTAssertTrue(Files.putBack(c), c.after) }; XCTAssertEqual(e.bad().count, 4); XCTAssertEqual(mode(d + "/행사 자료"), 0o555) // 되돌리기도 된다
    XCTAssertEqual(Check.repair(a), .ok); XCTAssertEqual(e.bad(), []); XCTAssertEqual(mode(d + "/행사 자료/안쪽"), 0o500) // 한 줄만 고치기
  }
  /// 못 고친 것은 까닭을 알려 주고, 임시 파일을 남기지 않는다. 여러 번 눌러도 매번 다시 해 본다
  func testSaysWhyStuck() {
    let lock = d + "/" + nfd("잠금.txt"), box = d + "/" + nfd("잠근 폴더"), z = d + "/자료.zip", w = d + "/쓰기금지", src = d + "/src"; put(lock); dir(box); put(box + "/" + nfd("속.txt")); dir(w); dir(src); put(src + "/" + nfd("견적서.txt"))
    sh("cd '\(d)' && ditto -c -k src 자료.zip && cp 자료.zip 쓰기금지/z.zip && rm -rf src"); chflags(lock, UInt32(UF_IMMUTABLE)); chflags(box, UInt32(UF_IMMUTABLE)); chflags(z, UInt32(UF_IMMUTABLE)); chmod(w, 0o555)
    let e = Engine(roots: [d]), n = { (p: String) in p.precomposedStringWithCanonicalMapping }, want: [String: Stuck] = [n(lock): .file, n(box): .file, n(box + "/" + nfd("속.txt")): .folder, n(z): .file]
    for _ in 0..<5 { XCTAssertEqual(e.fixAll(), want) }
    XCTAssertEqual(names(d).count, 4); XCTAssertEqual(Zip.broken(w + "/z.zip"), 0); XCTAssertEqual(mode(w), 0o555)
    var one: [String: Stuck] = [:]; Check.repair(lock, stuck: { one[$0] = $1 }); XCTAssertEqual(one, [n(lock): .file])
    chflags(lock, 0); chflags(box, 0); chflags(z, 0); XCTAssertEqual(e.fixAll(), [:]); XCTAssertEqual(e.bad(), []) // 잠금을 풀면 바로 된다
    XCTAssertEqual(Stuck(EROFS, d), .disk); XCTAssertEqual(Stuck(EACCES, "/usr/bin/true"), .right); XCTAssertEqual(Stuck(.taken, d), .taken); XCTAssertNil(Stuck(.nothing, d))
  }
  /// 못 읽는 폴더, 끊어진 바로가기, 제자리를 가리키는 바로가기가 섞여 있어도 끝까지 훑는다
  func testOddFolders() {
    dir(d + "/no"); chmod(d + "/no", 0); symlink("/없는 곳", d + "/" + nfd("끊긴 것")); symlink(d, d + "/loop"); dir(d + "/a/b"); put(d + "/a/b/" + nfd("깊은 곳.txt")); mkfifo(d + "/" + nfd("파이프"), 0o644)
    let e = Engine(roots: [d]); let t = Date(); e.fixAll(); XCTAssertLessThan(Date().timeIntervalSince(t), 5); XCTAssertTrue(names(d + "/a/b").contains { same($0, "깊은 곳.txt") }); XCTAssertEqual(e.bad(), [])
    XCTAssertEqual(Check.look(d + "/없는 파일.txt"), .unknown); XCTAssertEqual(Check.look(""), .unknown); XCTAssertEqual(Engine(roots: ["/없는 곳/폴더"]).bad().count, 0)
  }
  /// 이상한 이름도 내용은 그대로, 두 번 고쳐도 같은 결과
  func testOddNames() {
    let l = ["한글 😀 파일.txt", "줄\n바꿈.txt", "따옴표\"'`$().txt", "회의 10:30.txt", "ㅎㅏㄴ.txt", "\u{1112}\u{119E}\u{11AB}글.txt", "각\u{11A8}.txt", "が파일.txt", "é한글.txt", "한\u{200B}글.txt", " 앞뒤 빈칸 .txt", "점.으로.끝.", "확장자없음", String(repeating: "가", count: 80) + ".txt", "العربية 한글.txt", "한글.tar.gz"]
    for (i, n) in l.enumerated() { put(d + "/" + nfd(n), "\(i)") }
    let before = names(d).count; let e = Engine(roots: [d]); e.fixAll(); let once = names(d).sorted(); e.fixAll(); XCTAssertEqual(once, names(d).sorted())
    XCTAssertEqual(names(d).count, before); for (i, n) in l.enumerated() { XCTAssertEqual(text(d + "/" + n), "\(i)", n) }
    XCTAssertEqual(e.bad().count, 0); XCTAssertTrue(names(d).contains { same($0, String(repeating: "가", count: 80) + ".txt") })
  }
  /// 프로그램마다 저장하는 방식이 다르다. 어떻게 저장해도 이름이 고쳐지고 내용이 맞아야 한다
  func testEveryWayToSave() throws {
    let e = Engine(roots: [d]), out = d + "-out"; dir(out); defer { sh("rm -rf '\(out)'") }; e.start(); usleep(400_000); let f = FileManager.default
    put(d + "/" + nfd("바로 쓰기.txt"), "1")
    put(d + "/.tmp1", "2"); rename(d + "/.tmp1", d + "/" + nfd("임시로 쓰고 바꾸기.txt"))
    try Data("3".utf8).write(to: URL(fileURLWithPath: d + "/" + nfd("한 번에 바꿔치기.txt")), options: .atomic)
    let u = URL(fileURLWithPath: d + "/" + nfd("문서 저장.txt")); try Data("old".utf8).write(to: u); let n = URL(fileURLWithPath: out + "/new"); try Data("4".utf8).write(to: n); _ = try f.replaceItemAt(u, withItemAt: n, backupItemName: nil, options: .usingNewMetadataOnly)
    put(out + "/" + nfd("다른 폴더에서 옮기기.txt"), "5"); rename(out + "/" + nfd("다른 폴더에서 옮기기.txt"), d + "/" + nfd("다른 폴더에서 옮기기.txt"))
    try f.copyItem(atPath: { put(out + "/c", "6"); return out + "/c" }(), toPath: d + "/" + nfd("복사하기.txt"))
    put(d + "/" + nfd("맞바꾸기.txt"), "x"); put(d + "/.tmp7", "7"); renamex_np(d + "/.tmp7", d + "/" + nfd("맞바꾸기.txt"), UInt32(RENAME_SWAP))
    let fd = open(d + "/" + nfd("쓰는 중.txt"), O_CREAT | O_WRONLY, 0o644); for _ in 0..<10 { write(fd, "8", 1); usleep(60_000) }; close(fd) // 열어 둔 채 계속 쓰기
    let want = [("바로 쓰기", "1"), ("임시로 쓰고 바꾸기", "2"), ("한 번에 바꿔치기", "3"), ("문서 저장", "4"), ("다른 폴더에서 옮기기", "5"), ("복사하기", "6"), ("맞바꾸기", "7"), ("쓰는 중", "88888888 88".replacingOccurrences(of: " ", with: ""))]
    XCTAssertTrue(until { want.allSatisfy { w in self.names(self.d).contains { self.same($0, w.0 + ".txt") } } }, "\(names(d).filter(Hangul.isSplit))"); for w in want { XCTAssertEqual(text(d + "/" + w.0 + ".txt"), w.1, w.0) }
    // 같은 파일을 열 번 더 저장해도 하나로 남는다
    for i in 0..<10 { try Data("다시 \(i)".utf8).write(to: URL(fileURLWithPath: d + "/" + nfd("바로 쓰기.txt")), options: .atomic); usleep(50_000) }; sleep(1); XCTAssertEqual(text(d + "/바로 쓰기.txt"), "다시 9"); XCTAssertEqual(names(d).filter { Hangul.joined($0) == "바로 쓰기.txt" }.count, 1); e.stop()
  }
  /// 마구 만든 폴더를 통째로 고쳐도 파일 수와 내용이 그대로이고, 한글이 아닌 이름은 바뀌지 않는다
  func testRandomTree() {
    var g = SystemRandomNumberGenerator(); let bits = ["보고서", "견적", "최종", "report", "2026", " ", "-", "사진", "é", "が", "😀", "_v2", "꽃값", "읽음"]; var dirs = [d], made = 0
    for _ in 0..<60 { let p = dirs.randomElement(using: &g)! + "/" + nfd((0..<3).map { _ in bits.randomElement(using: &g)! }.joined()) + "\(dirs.count)"; if mkdir(p, 0o755) == 0 { dirs.append(p) } }
    for i in 0..<2000 { let s = (0..<Int.random(in: 1...4, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined() + " \(i).txt"; put(dirs.randomElement(using: &g)! + "/" + (Bool.random(using: &g) ? nfd(s) : s.precomposedStringWithCanonicalMapping), "내용 \(i)"); made += 1 }
    func all() -> [(String, String)] { var o: [(String, String)] = []; Files.walk(d, deep: true) { f, n in if n.hasSuffix(".txt") { o.append((n, self.text(f + "/" + n) ?? "못 읽음")) } }; return o.sorted { $0.1 < $1.1 } }
    let a = all(); XCTAssertEqual(a.count, made); let e = Engine(roots: [d]); XCTAssertGreaterThan(e.bad(limit: .max).count, 100); e.fixAll(); let b = all(); XCTAssertEqual(b.count, made); XCTAssertEqual(e.bad().count, 0)
    for (x, y) in zip(a, b) { XCTAssertEqual(x.1, y.1); XCTAssertTrue(same(Hangul.joined(x.0), y.0)); if !Hangul.isSplit(x.0) { XCTAssertTrue(same(x.0, y.0)) } }
  }
  /// 영어 이름을 담지 않고 훑는 빠른 방법과 다 담는 방법의 답이 언제나 같다. 망가뜨린 압축까지
  func testQuickZipLookAgrees() throws {
    let w = d + "/w"; dir(w + "/sub"); for i in 0..<30 { put(w + "/file \(i).js"); if i % 5 == 0 { put(w + "/sub/" + nfd("보고서 \(i).txt")); put(w + "/사진 \(i).jpg") } }
    sh("cd '\(w)' && zip -q -r ../a.zip . && ditto -c -k . ../b.zip && zip -q -r ../c.zip 'file 1.js' 'file 2.js'"); var g = SystemRandomNumberGenerator(), alive = 0
    func slow(_ p: String) -> Int? {
      guard let h = try? FileHandle(forReadingFrom: URL(fileURLWithPath: p)) else { return nil }; defer { try? h.close() }
      guard let b = try? Zip.book(h), let n = Zip.plan(b) else { return nil }
      let own = b.entries.indices.filter { !(String(decoding: n[$0], as: UTF8.self).split(separator: "/").last ?? "").hasPrefix("._") }, c = own.filter { i in b.entries[i].name.contains { $0 > 127 } && (b.entries[i].flags & 0x800 == 0 || b.entries[i].name != n[i]) }.count
      return c > 0 ? c : Zip.count(b, n)
    }
    for z in ["a", "b", "c"] {
      let good = [UInt8](try Data(contentsOf: URL(fileURLWithPath: d + "/\(z).zip"))), p = d + "/f.zip"
      for i in 0..<700 { var b = good; if i > 0 { for _ in 0..<(1 + i % 3) { b[Int.random(in: max(0, b.count - 3000)..<b.count, using: &g)] = UInt8.random(in: 0...255, using: &g) } }; try Data(b).write(to: URL(fileURLWithPath: p)); let s = slow(p); XCTAssertEqual(Zip.broken(p), s); if s != nil { alive += 1 } }
    }
    XCTAssertGreaterThan(alive, 300); XCTAssertNil(Zip.broken(d + "/c.zip")); XCTAssertTrue(Zip.readable(d + "/c.zip")); XCTAssertEqual(Check.look(d + "/c.zip"), .plain)
  }
  /// 지켜보던 폴더가 지워졌다 다시 생기거나 이름이 바뀌어도 앱이 죽지 않고, 다시 생기면 계속 고친다
  func testWatchedFolderGoesAway() {
    let w = d + "/look"; dir(w); let e = Engine(roots: [w]); e.start(); usleep(400_000); put(w + "/" + nfd("처음.txt")); XCTAssertTrue(until { self.names(w).contains { self.same($0, "처음.txt") } })
    sh("rm -rf '\(w)'"); usleep(500_000); XCTAssertEqual(e.bad().count, 0); dir(w); usleep(500_000); put(w + "/" + nfd("다시.txt")); XCTAssertTrue(until { self.names(w).contains { self.same($0, "다시.txt") } }, "다시 만든 폴더를 안 봄"); e.stop()
  }
  /// 갑자기 꺼져서 남은 우리 임시 파일만 치운다. 방금 만든 것과 이름이 비슷한 다른 파일은 둔다
  func testLeftovers() {
    let old = d + "/.\(UUID().uuidString).jaso.tmp", new = d + "/.\(UUID().uuidString).jaso.tmp", other = d + "/.내 메모.jaso.tmp"
    for p in [old, new, other] { put(p) }; for p in [old, other] { var t = [timeval(tv_sec: time(nil) - 7200, tv_usec: 0), timeval(tv_sec: time(nil) - 7200, tv_usec: 0)]; utimes(p, &t) }
    XCTAssertEqual(Engine(roots: [d]).bad(), []); XCTAssertEqual(access(old, F_OK), -1); XCTAssertEqual(access(new, F_OK), 0); XCTAssertEqual(access(other, F_OK), 0)
  }
  /// 점 색을 바꾸면 새 색 하나만 남고, 다른 태그와 떼기는 그대로 된다
  func testDotColor() {
    let p = d + "/" + nfd("견적서.txt"); put(p); defer { Tag.color = 6 }; XCTAssertTrue(Tag.write(p, ["업무\n4"]))
    for c in Tag.colors { Tag.color = c; XCTAssertTrue(Tag.put(p)); XCTAssertEqual(Tag.all(p), ["업무\n4", "이름 깨짐\n\(c)"]) }; XCTAssertTrue(Tag.take(p)); XCTAssertEqual(Tag.all(p), ["업무\n4"])
  }
  /// 여러 곳에서 한꺼번에 불러도 엉키지 않는다
  func testAllAtOnce() {
    let e = Engine(roots: [d]); e.start(); usleep(300_000)
    DispatchQueue.concurrentPerform(iterations: 8) { k in for i in 0..<60 { switch k % 4 { case 0: self.put(self.d + "/" + self.nfd("파일 \(k)-\(i).txt"), "\(k)-\(i)"); case 1: _ = e.bad(); case 2: _ = Engine.dots(e.bad(), live: e.live); default: e.keep(self.d + "/지킬 것 \(i).txt"); if i % 10 == 0 { e.fixAll(); e.cleanDots() } } } }
    XCTAssertTrue(until { self.names(self.d).count == 120 && !self.names(self.d).contains(where: Hangul.isSplit) }); for k in [0, 4] { for i in 0..<60 { XCTAssertEqual(text(d + "/파일 \(k)-\(i).txt"), "\(k)-\(i)") } }; e.stop()
  }
  /// 아무 이름으로나 묶어도 풀면 파일 수와 내용이 같다
  func testRandomPack() throws {
    var g = SystemRandomNumberGenerator(); let w = d + "/묶음", bits = ["보고서", "CON", "a", "A", " ", ".", ":", "?", "*", "사진", "😀", "\\", "|", "가"]; dir(w); var sums = Set<String>()
    for i in 0..<300 { let n = nfd((0..<Int.random(in: 1...5, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined()); if n.hasPrefix(".") || n.trimmingCharacters(in: .whitespaces).isEmpty { continue }; let t = String(repeating: "줄 \(i)\n", count: Int.random(in: 0...3000, using: &g)) + "\(i)"; if access(w + "/" + n, F_OK) != 0 { put(w + "/" + n, t); sums.insert(t) } }
    guard case .made(let z, let left) = Pack.make([w], spare: d) else { return XCTFail() }; XCTAssertEqual(left, 0); let o = d + "/out"; dir(o); sh("ditto -x -k '\(z)' '\(o)'"); var got = Set<String>(), bad: [String] = []
    Files.walk(o, deep: true) { f, n in if let t = self.text(f + "/" + n) { got.insert(t) }; if n.contains(where: { "\\/:*?\"<>|".contains($0) }) || n.hasSuffix(".") || n.hasSuffix(" ") || Hangul.isSplit(n) { bad.append(n) } }
    XCTAssertEqual(got, sums); XCTAssertEqual(bad, [])
  }
}
