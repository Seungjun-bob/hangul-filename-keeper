import XCTest
import CoreServices
@testable import JasoCore

final class JasoTests: XCTestCase {
  var d = ""
  override func setUp() { d = NSTemporaryDirectory() + "jaso-" + UUID().uuidString; try! FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); d = String(cString: realpath(d, nil)) }
  override func tearDown() { try? FileManager.default.removeItem(atPath: d) }
  func nfd(_ s: String) -> String { s.decomposedStringWithCanonicalMapping }
  func same(_ a: String, _ b: String) -> Bool { Array(a.unicodeScalars) == Array(b.unicodeScalars) }
  func make(_ p: String, _ t: String = "a") { XCTAssertTrue(p.withCString { c in let f = open(c, O_CREAT | O_WRONLY | O_TRUNC, 0o644); defer { close(f) }; return t.withCString { write(f, $0, strlen($0)) } >= 0 }) }
  func names(_ p: String) -> [String] { Files.list(p)!.map(\.name).sorted() }
  func until(_ s: Double = 6, _ ok: () -> Bool) -> Bool { let e = Date() + s; while Date() < e { if ok() { return true }; usleep(20000) }; return ok() }
  func sh(_ a: [String], _ cwd: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = a; p.currentDirectoryURL = URL(fileURLWithPath: cwd); p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0, a.joined(separator: " ")) }

  func testJoinEverySyllable() {
    for v in 0xAC00...0xD7A3 { let s = String(Unicode.Scalar(UInt32(v))!); XCTAssertTrue(same(Hangul.joined(nfd(s)), s)) }
  }
  func testLeavesOthersAlone() {
    for s in ["cafe\u{301}.txt", "か\u{3099}.txt", "\u{F900}.txt", "report.docx", "보고서.docx", "\u{1100}.txt", "ㅎㅏㄴ.txt"] { XCTAssertFalse(Hangul.isSplit(s)); XCTAssertTrue(same(Hangul.joined(s), s)) }
    XCTAssertTrue(same(Hangul.joined(nfd("보고서") + "e\u{301}"), "보고서e\u{301}"))
  }
  func testFixAndPutBack() {
    make(d + "/" + nfd("견적서.xlsx"), "내용")
    guard case .fixed(let c) = Files.fixName(folder: d, name: nfd("견적서.xlsx")) else { return XCTFail() }
    XCTAssertTrue(same(names(d)[0], "견적서.xlsx"))
    XCTAssertEqual(Files.fixName(folder: d, name: nfd("견적서.xlsx")), .nothing) // 이미 고친 것은 또 고치지 않는다
    XCTAssertEqual(try! String(contentsOfFile: d + "/견적서.xlsx", encoding: .utf8), "내용")
    XCTAssertTrue(Files.putBack(c)); XCTAssertTrue(same(names(d)[0], nfd("견적서.xlsx")))
  }
  func testLeavesTemporaryAndSealed() {
    for n in ["~$보고서.docx", ".숨김.txt", "받는중.pdf.crdownload"] { make(d + "/" + nfd(n)); XCTAssertEqual(Files.fixName(folder: d, name: nfd(n)), .nothing, n) }
    let e = Engine(roots: [d])
    XCTAssertFalse(e.watched(d + "/앱.app/Contents")); XCTAssertFalse(e.watched(d + "/node_modules/x")); XCTAssertFalse(e.watched("/other")); XCTAssertTrue(e.watched(d + "/문서"))
  }
  /// 엑셀처럼 임시 파일에 쓰고 원래 파일을 지운 뒤 풀어진 이름으로 갈아 끼운다
  func resave(_ name: String, _ t: String) { let tmp = d + "/.저장중.tmp"; make(tmp, t); unlink(d + "/" + name); XCTAssertEqual(rename(tmp, d + "/" + nfd(name)), 0) }
  /// 문서를 열어 두고 몇 번을 다시 저장해도 그때마다 고친다(엑셀로 저장해 보다 찾음: 네 번째부터 깨진 채 남았음)
  func testKeepsFixingWhileSaving() {
    let e = Engine(roots: [d]); XCTAssertTrue(e.start()); usleep(500_000)
    for i in 1...12 { resave("견적서.xlsx", "저장 \(i)"); XCTAssertTrue(until(3) { let n = self.names(self.d); return n.count == 1 && !Hangul.isSplit(n[0]) }, "\(i)번째 저장이 깨진 채 남음"); XCTAssertEqual(try? String(contentsOfFile: d + "/견적서.xlsx", encoding: .utf8), "저장 \(i)") }
    e.stop()
  }
  /// 쉴 새 없이 다시 쓰면 쉬엄쉬엄 고치되 마지막 것은 꼭 고친다
  func testManySavesEndFixed() {
    let e = Engine(roots: [d]); e.many = 4; e.breath = 1.5; var n = 0; e.onFix = { _ in n += 1 }; XCTAssertTrue(e.start()); usleep(500_000)
    for i in 0..<20 { resave("기록.txt", "\(i)"); usleep(200_000) }
    let busy = n; XCTAssertTrue(until(5) { !Hangul.isSplit(self.names(self.d)[0]) }); XCTAssertLessThan(busy, 10); XCTAssertEqual(try? String(contentsOfFile: d + "/기록.txt", encoding: .utf8), "19"); e.stop()
  }
  /// 내용은 그대로인데 이름만 자꾸 되돌리는 프로그램과는 세 번까지만 다툰다
  func testStopsFightingOverName() {
    let e = Engine(roots: [d]); var n = 0; e.onFix = { _ in n += 1 }; XCTAssertTrue(e.start()); usleep(500_000); make(d + "/" + nfd("다툼.txt"))
    for _ in 0..<8 { _ = until(1) { !Hangul.isSplit(self.names(self.d)[0]) }; rename(d + "/다툼.txt", d + "/" + nfd("다툼.txt")); usleep(300_000) }
    XCTAssertEqual(n, 3); XCTAssertTrue(Hangul.isSplit(names(d)[0])); e.stop()
  }
  func testWatchOneManyAndFolders() {
    let e = Engine(roots: [d]); var loops = 0; e.onFix = { _ in loops += 1 }; XCTAssertTrue(e.start()); usleep(500_000)
    make(d + "/" + nfd("하나.hwp")); XCTAssertTrue(until { self.names(self.d).allSatisfy { !Hangul.isSplit($0) } })
    for i in 0..<5 { try! "내용\(i)".write(toFile: d + "/저장.docx", atomically: true, encoding: .utf8) }
    XCTAssertTrue(until { self.names(self.d).count == 2 && self.names(self.d).allSatisfy { !Hangul.isSplit($0) } })
    for i in 0..<1000 { make(d + "/" + nfd("사진 \(i).jpg")) }
    XCTAssertTrue(until { self.names(self.d).allSatisfy { !Hangul.isSplit($0) } }); XCTAssertEqual(names(d).count, 1002)
    let out = d + "-밖"; try! FileManager.default.createDirectory(atPath: out + "/" + nfd("위/아래"), withIntermediateDirectories: true); make(out + "/" + nfd("위/아래/안쪽.txt"))
    XCTAssertEqual(rename(out + "/" + nfd("위"), d + "/" + nfd("위")), 0); try? FileManager.default.removeItem(atPath: out)
    XCTAssertTrue(until { var bad = 0; Files.walk(self.d, deep: true) { if Hangul.isSplit($1) { bad += 1 } }; return bad == 0 })
    usleep(400_000); let n = loops; usleep(800_000); XCTAssertEqual(loops, n, "헛돌지 않아야 한다"); e.stop()
  }
  func testCatchUpAfterRestart() {
    let e = Engine(roots: [d]); e.start(); usleep(400_000); make(d + "/first.txt"); usleep(600_000); let last = e.lastEvent; e.stop()
    make(d + "/" + nfd("꺼진 사이.txt")); usleep(300_000); let f = Engine(roots: [d]); f.start(since: last)
    XCTAssertTrue(until { self.names(self.d).allSatisfy { !Hangul.isSplit($0) } }); f.stop()
  }
  func testStopsWhenAnotherAppPutsItBack() {
    let p = d + "/" + nfd("싸움.txt"); make(p); let e = Engine(roots: [d]); var n = 0; e.onFix = { c in n += 1; DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { _ = Files.putBack(c) } }; e.start(); usleep(400_000)
    make(p, "b"); sleep(3); let end = n; XCTAssertGreaterThan(n, 0); XCTAssertLessThanOrEqual(n, 6, "처음 만든 것과 다시 저장한 것, 세 번씩")
    sleep(3); XCTAssertEqual(n, end, "물러난 뒤에는 더 건드리지 않는다"); e.stop()
  }
  /// 옛날 파일은 열어 보거나 꼬리표가 붙어도 그대로 두고, 다시 저장하면 고친다
  func testLookingDoesNotRename() {
    let p = d + "/" + nfd("옛날.txt"); make(p); sleep(50) /* 막 만든 파일은 맥이 예전 알림을 합쳐 보낸다 */; let e = Engine(roots: [d]); e.start(); usleep(500_000)
    setxattr(p, "test", "a", 1, 0, 0); chmod(p, 0o600); close(open(p, O_RDONLY)); sleep(1); XCTAssertTrue(same(names(d)[0], nfd("옛날.txt")))
    make(p, "b"); XCTAssertTrue(until { self.same(self.names(self.d)[0], "옛날.txt") }); e.stop()
  }
  func testFloodLeavesOldFiles() {
    make(d + "/" + nfd("옛날.txt")); sleep(4); let e = Engine(roots: [d]); e.start(); usleep(500_000); for i in 0..<300 { make(d + "/" + nfd("새것 \(i).txt")) }
    XCTAssertTrue(until { self.names(self.d).filter { Hangul.isSplit($0) }.count == 1 }, "남은 것 \(names(d).filter(Hangul.isSplit).count)"); XCTAssertTrue(names(d).contains { same($0, nfd("옛날.txt")) }); e.stop()
  }
  /// 점을 붙이고 떼도 내용, 수정한 날짜, 다른 태그는 그대로
  func testDotKeepsOthers() {
    let p = d + "/" + nfd("견적서.txt"); make(p, "내용"); var a = stat(), b = stat(); lstat(p, &a)
    XCTAssertTrue(Tag.write(p, ["업무\n4", "Red\n6"])); XCTAssertTrue(Tag.put(p)); XCTAssertTrue(Tag.put(p)); XCTAssertEqual(Tag.all(p), ["업무\n4", "Red\n6", Tag.red])
    XCTAssertTrue(Tag.take(p)); XCTAssertEqual(Tag.all(p), ["업무\n4", "Red\n6"]); lstat(p, &b); XCTAssertEqual(a.st_mtimespec.tv_nsec, b.st_mtimespec.tv_nsec); XCTAssertEqual(try! String(contentsOfFile: p, encoding: .utf8), "내용")
    XCTAssertTrue(Tag.write(p, [])); Tag.put(p); Tag.take(p); XCTAssertEqual(getxattr(p, Tag.key, nil, 0, 0, 0), -1) // 우리 것뿐이었으면 흔적도 남기지 않는다
    setxattr(p, Tag.key, "x?", 2, 0, 0); XCTAssertFalse(Tag.put(p)); XCTAssertEqual(getxattr(p, Tag.key, nil, 0, 0, 0), 2) // 읽지 못하는 것은 건드리지 않는다
  }
  /// 멈춰 있던 동안 만든 파일에는 바로 점이 붙고, 그 알림 때문에 이름이 바뀌지는 않는다. 다시 저장하거나 이름을 바꾸면 고친다
  func testMadeWhilePausedGetsDotNow() {
    let p = d + "/" + nfd("멈춘 동안.txt"), r = d + "/" + nfd("이름 바꿀 것.txt"); make(p); make(r); usleep(1_100_000); let e = Engine(roots: [d]); e.start(); usleep(300_000)
    XCTAssertFalse(Engine.dots(e.bad(), live: e.live)); XCTAssertTrue(Tag.on(p)); XCTAssertTrue(Tag.on(r)); sleep(3); XCTAssertEqual(e.bad().count, 2)
    let h = FileHandle(forWritingAtPath: p)!; h.seekToEndOfFile(); h.write(Data("b".utf8)); h.closeFile(); rename(r, d + "/" + nfd("바꾼 이름.txt"))
    XCTAssertTrue(until { e.bad().isEmpty }); XCTAssertTrue(names(d).contains { same($0, "멈춘 동안.txt") }); XCTAssertTrue(names(d).contains { same($0, "바꾼 이름.txt") }); XCTAssertFalse(Tag.on(d + "/멈춘 동안.txt")); e.stop()
    // 지켜보는 동안 막 생긴 파일은 곧 고칠 것이라 점을 미룬다
    let q = d + "/" + nfd("막 생긴 것.txt"); make(q); XCTAssertTrue(Engine.dots([q], live: e.live)); XCTAssertFalse(Tag.on(q))
  }
  /// 점이 붙었거나 열어 본 옛날 파일은 새 파일이 쏟아져도, 맥이 알림을 건너뛰어도 이름이 바뀌지 않는다
  func testDottedOldFilesStay() {
    for i in 0..<80 { make(d + "/" + nfd("옛날 \(i).txt")) }; sleep(61); let e = Engine(roots: [d]); e.start(); usleep(500_000)
    let old = e.bad(); XCTAssertEqual(old.count, 80); XCTAssertFalse(Engine.dots(Array(old.prefix(60)), live: e.live)); for p in old.suffix(20) { setxattr(p, "test", "a", 1, 0, 0) }
    for i in 0..<300 { make(d + "/" + nfd("새것 \(i).txt")) }
    XCTAssertTrue(until { self.names(self.d).filter { self.same($0, Hangul.joined($0)) }.count == 300 }); sleep(1); XCTAssertEqual(e.bad().count, 80); XCTAssertEqual(old.filter(Tag.on).count, 60)
    e.stop(); e.handle([(d, UInt32(kFSEventStreamEventFlagMustScanSubDirs))]); XCTAssertEqual(e.bad().count, 80)
    make(d + "/" + nfd("놓친 것.txt")); e.handle([(d, UInt32(kFSEventStreamEventFlagMustScanSubDirs))]); XCTAssertEqual(e.bad().count, 80); XCTAssertTrue(names(d).contains { same($0, "놓친 것.txt") })
    make(d + "/" + nfd("방금.hwp")); XCTAssertTrue(Engine.dots(e.bad(), live: e.live)) // 방금 만든 것은 조금 뒤에
    e.cleanDots(all: true); XCTAssertEqual(old.filter(Tag.on).count, 0); XCTAssertEqual(e.bad().count, 81)
  }
  /// 고치면 점이 떨어지고, 쓰는 사람이 한글 없는 이름으로 바꿔도 떨어진다
  func testFixingTakesDot() {
    let p = d + "/" + nfd("보고서.txt"), q = d + "/" + nfd("사진.txt"); make(p); make(q); Tag.write(p, ["업무\n4"]); Tag.put(p); Tag.put(q)
    Check.repair(p); XCTAssertTrue(names(d).contains { same($0, "보고서.txt") }); XCTAssertEqual(Tag.all(p), ["업무\n4"])
    let e = Engine(roots: [d]); e.start(); usleep(500_000); rename(q, d + "/photo.txt"); XCTAssertTrue(until { !Tag.on(self.d + "/photo.txt") }); e.stop()
  }
  func testNeighborsAreNotTouched() {
    make(d + "/" + nfd("옛날.txt")); sleep(2) /* 막 만든 것은 새 파일로 친다 */; let e = Engine(roots: [d]); e.start(); usleep(400_000); make(d + "/" + nfd("새것.txt"))
    XCTAssertTrue(until { self.names(self.d).contains { self.same($0, "새것.txt") } }); usleep(400_000); XCTAssertTrue(names(d).contains { same($0, nfd("옛날.txt")) }); e.stop()
  }
  /// 한 폴더에 조금씩 잇따라 생겨도(알림 묶음마다 50개 아래) 하나도 빠뜨리지 않는다
  func testTrickle() {
    let e = Engine(roots: [d]); e.start(); usleep(400_000)
    for k in 0..<20 { for i in 0..<20 { make(d + "/" + nfd("파일\(k)번 \(i).txt")) }; usleep(60_000) }
    XCTAssertTrue(until { self.names(self.d).count == 400 && self.names(self.d).allSatisfy { !Hangul.isSplit($0) } }, "남은 것 \(names(d).filter(Hangul.isSplit).count)"); e.stop()
  }
  /// 일부러 망가뜨린 압축 3,000개를 열어도 앱이 죽지 않고, 고치지 못한 것은 그대로 둔다
  func testBrokenZips() throws {
    let z = box(3), good = [UInt8](try Data(contentsOf: URL(fileURLWithPath: z))), p = d + "/f.zip"; var g = SystemRandomNumberGenerator(), fixed = 0
    for i in 0..<3000 {
      var b = good; for _ in 0...(i % 6) { b[Int.random(in: (i % 2 == 0 ? b.count - 500 : 0)..<b.count, using: &g)] = UInt8.random(in: 0...255, using: &g) }
      if i % 10 == 0 { b = Array(b.prefix(Int.random(in: 0..<b.count, using: &g))) }
      let data = Data(b); try data.write(to: URL(fileURLWithPath: p)); _ = Zip.broken(p)
      if case .fixed = Zip.fix(p) { fixed += 1 } else { XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: p)), data) }
    }
    XCTAssertGreaterThan(fixed, 0); XCTAssertFalse(names(d).contains { $0.hasSuffix(".jaso.tmp") })
  }
  func testZipKeepsPrivatePermission() { let z = box(3); chmod(z, 0o600); guard case .fixed = Zip.fix(z) else { return XCTFail() }; var s = stat(); stat(z, &s); XCTAssertEqual(s.st_mode & 0o777, 0o600) }
  /// 비밀번호를 건 압축도 비밀번호 없이 이름만 고치고, 고친 뒤 비밀번호로 풀린다
  func testPasswordZip() throws {
    let w = d + "/비밀"; try FileManager.default.createDirectory(atPath: w, withIntermediateDirectories: true); make(w + "/" + nfd("견적서.txt"), "내용")
    sh(["zip", "-q", "-r", "-P", "1234", d + "/p.zip", "."], w); XCTAssertGreaterThan(Zip.broken(d + "/p.zip") ?? 0, 0)
    guard case .fixed = Zip.fix(d + "/p.zip") else { return XCTFail() }; XCTAssertEqual(Zip.broken(d + "/p.zip"), 0)
    sh(["unzip", "-q", "-P", "1234", "p.zip", "-d", "out"], d); XCTAssertEqual(try String(contentsOfFile: d + "/out/견적서.txt", encoding: .utf8), "내용")
  }
  /// 안을 볼 수 없는 압축을 보내도 된다고 하지 않는다
  func testOtherArchives() { for n in ["사진.7z", "사진.rar", "사진.alz", "사진.egg"] { make(d + "/" + n); XCTAssertEqual(Check.look(d + "/" + n), .packed) }; make(d + "/" + nfd("모음.7z")); XCTAssertEqual(Check.look(d + "/" + nfd("모음.7z")), .name) }
  func out(_ a: [String], _ cwd: String) -> String { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = a; p.currentDirectoryURL = URL(fileURLWithPath: cwd); p.standardOutput = o; try! p.run(); let t = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: t, as: UTF8.self) }
  /// 보낼 압축: 이름을 합치고, 맥 전용 파일을 빼고, 윈도우에서 못 쓰는 글자와 겹치는 이름을 바꾸고, 원본은 그대로 둔다
  func testPack() throws {
    let w = d + "/" + nfd("보낼 것"), f = FileManager.default; try f.createDirectory(atPath: w + "/" + nfd("빈 폴더"), withIntermediateDirectories: true); try f.createDirectory(atPath: w + "/__MACOSX", withIntermediateDirectories: true)
    let big = String(repeating: "한글 내용 0123456789\n", count: 60000)
    make(w + "/" + nfd("견적서.txt"), "내용"); make(w + "/" + nfd("큰 파일.txt"), big); make(w + "/회의 10:30?.txt", "b"); make(w + "/.DS_Store"); make(w + "/._a"); make(w + "/__MACOSX/x"); make(w + "/" + nfd("빈.txt"), "")
    symlink("/etc/hosts", w + "/link"); make(d + "/" + nfd("견적서.txt"), "밖"); let other = d + "/x"; try f.createDirectory(atPath: other, withIntermediateDirectories: true); make(other + "/" + nfd("견적서.txt"), "둘째")
    guard case .made(let z, let left) = Pack.make([w, d + "/" + nfd("견적서.txt"), other + "/" + nfd("견적서.txt")], spare: d) else { return XCTFail() }
    XCTAssertEqual(left, 1); let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "MMdd"; let base = "files-" + day.string(from: Date()); XCTAssertEqual(Files.realName(z)!, base + ".zip", "압축 파일 이름은 영어"); XCTAssertEqual(Zip.broken(z), 0)
    let list = out(["python3", "-c", "import zipfile,sys;z=zipfile.ZipFile(sys.argv[1]);assert z.testzip() is None;print('|'.join(sorted(i.filename+('' if i.flag_bits&0x800 else '!') for i in z.infolist())))", z], d)
    XCTAssertTrue(same(list, ["견적서 2.txt", "견적서.txt", "보낼 것/", "보낼 것/견적서.txt", "보낼 것/빈 폴더/", "보낼 것/빈.txt", "보낼 것/큰 파일.txt", "보낼 것/회의 10_30_.txt"].sorted { Array($0.unicodeScalars.map(\.value)).lexicographicallyPrecedes(Array($1.unicodeScalars.map(\.value))) }.joined(separator: "|") + "\n"), list)
    for t in [["unzip", "-q", z, "-d", d + "/u"], ["ditto", "-x", "-k", z, d + "/t"], ["bsdtar", "-xf", z, "-C", d + "/b"]] {
      let to = t.last!; try f.createDirectory(atPath: to, withIntermediateDirectories: true); sh(t, d)
      XCTAssertEqual(try String(contentsOfFile: to + "/보낼 것/큰 파일.txt", encoding: .utf8), big, t[0]); XCTAssertEqual(try String(contentsOfFile: to + "/견적서 2.txt", encoding: .utf8), "둘째", t[0]); XCTAssertEqual(try f.attributesOfItem(atPath: to + "/보낼 것/빈.txt")[.size] as? Int, 0)
    }
    XCTAssertTrue(Files.list(w)!.contains { same($0.name, nfd("견적서.txt")) }); XCTAssertFalse(names(d).contains { $0.hasSuffix(".tmp") })
    guard case .made(let z2, _) = Pack.make([d + "/" + nfd("견적서.txt")], spare: d), case .made(let z3, _) = Pack.make([d + "/" + nfd("견적서.txt")], spare: d) else { return XCTFail() }
    XCTAssertEqual(Files.realName(z2)!, base + "-2.zip"); XCTAssertEqual(Files.realName(z3)!, base + "-3.zip")
  }
  /// 맥 압축에 딸려 들어간 ._ 파일은 깨지는 이름으로 세지 않는다
  func testZipCountsOnlyRealFiles() throws {
    let w = d + "/z"; try FileManager.default.createDirectory(atPath: w, withIntermediateDirectories: true); for i in 1...3 { let p = w + "/" + nfd("현장 \(i).jpg"); make(p); setxattr(p, "test", "a", 1, 0, 0) }
    sh(["ditto", "-c", "-k", w, d + "/z.zip"], d); XCTAssertTrue(out(["zipinfo", "-1", d + "/z.zip"], d).contains("._")); XCTAssertEqual(Zip.broken(d + "/z.zip"), 3)
    guard case .fixed = Zip.fix(d + "/z.zip") else { return XCTFail() }; XCTAssertEqual(Zip.broken(d + "/z.zip"), 0)
  }
  func testPackRefuses() throws {
    let p = d + "/못 읽음.txt"; make(p); chmod(p, 0); guard case .failed = Pack.make([p], spare: d) else { return XCTFail() }
    guard case .failed = Pack.make([d + "/없음.txt"], spare: d) else { return XCTFail() }; XCTAssertEqual(names(d).count, 1, "만들다 만 것이 남지 않는다")
    let big = d + "/큰 영상.mov"; make(big); truncate(big, 5_000_000_000); guard case .failed = Pack.make([big], spare: d) else { return XCTFail() }
    let ro = d + "/잠긴"; try FileManager.default.createDirectory(atPath: ro, withIntermediateDirectories: true); make(ro + "/a.txt"); chmod(ro, 0o555); defer { chmod(ro, 0o755) }
    guard case .made(let z, _) = Pack.make([ro + "/a.txt"], spare: d) else { return XCTFail() }; XCTAssertEqual(z, d + "/a.zip")
  }
  /// 원드라이브 폴더: 임시 이름을 거쳐 바꾸고, 거치다 만 것은 마저 바꾼다. 홈을 보면서 ~/Library 안의 드라이브 폴더만 따로 골라도 된다
  func testOneDrive() throws {
    let one = d + "/Library/CloudStorage/OneDrive-시험", f = FileManager.default; try f.createDirectory(atPath: one, withIntermediateDirectories: true); XCTAssertTrue(Files.detour(one)); XCTAssertFalse(Files.detour(d))
    let e = Engine(roots: [d, one], skip: [d + "/Library"]); XCTAssertTrue(e.watched(one)); XCTAssertFalse(e.watched(d + "/Library/Mail")); XCTAssertTrue(e.watched(d + "/문서"))
    e.start(); usleep(500_000); for i in 0..<50 { make(one + "/" + nfd("보고서 \(i).docx"), "\(i)") }
    XCTAssertTrue(until { let n = self.names(one); return n.count == 50 && n.allSatisfy { !Hangul.isSplit($0) && $0.hasSuffix(".docx") } }); XCTAssertEqual(try String(contentsOfFile: one + "/보고서 7.docx", encoding: .utf8), "7"); e.stop()
    make(one + "/거치다 만 것.txt.jaso-tmp"); make(d + "/남의 것.jaso-tmp"); _ = e.bad(); XCTAssertTrue(names(one).contains("거치다 만 것.txt")); XCTAssertTrue(names(d).contains("남의 것.jaso-tmp"))
  }
  /// 안을 읽을 수 없는 zip을 보내도 된다고 하지 않는다. 압축 고치기를 끄면 압축은 그대로 둔다
  func testUnreadableZipAndZipsOff() {
    make(d + "/망가짐.zip", "zip 아님"); XCTAssertEqual(Check.look(d + "/망가짐.zip"), .packed)
    let e = Engine(roots: [d]); e.zips = false; e.start(); usleep(500_000); let z = box(2); sleep(3); XCTAssertGreaterThan(Zip.broken(z) ?? 0, 0); e.stop()
  }
  func testKeptStaysAsIs() {
    let e = Engine(roots: [d], kept: [d + "/그대로.txt"]); e.start(); usleep(400_000); make(d + "/" + nfd("그대로.txt")); make(d + "/" + nfd("고침.txt"))
    XCTAssertTrue(until { self.names(self.d).contains { self.same($0, "고침.txt") } }); XCTAssertTrue(names(d).contains { same($0, nfd("그대로.txt")) }); e.stop()
  }
  func testOldFiles() {
    for i in 0..<5 { make(d + "/" + nfd("옛날\(i).txt")) }
    let e = Engine(roots: [d]); _ = box(3); XCTAssertEqual(e.bad().count, 5 + 1 + 3 + 1); e.fixAll(); XCTAssertEqual(e.bad(), [])
  }

  func box(_ n: Int = 40) -> String {
    let f = d + "/" + nfd("자료"); try! FileManager.default.createDirectory(atPath: f, withIntermediateDirectories: true)
    for i in 0..<n { make(f + "/" + nfd("보고서 \(i).txt"), String(repeating: "내용\(i)", count: 500)) }
    sh(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", f, d + "/a.zip"], d); return d + "/a.zip"
  }
  func testVerdict() {
    XCTAssertEqual(Check.onWindows("견적서 값.xlsx"), "ㄱㅕㄴㅈㅓㄱㅅㅓ ㄱㅏㅄ.xlsx")
    make(d + "/plain.txt"); make(d + "/보내도됨.txt"); make(d + "/" + nfd("깨짐.txt")); let z = box(3)
    XCTAssertEqual(Check.look(d + "/plain.txt"), .plain); XCTAssertEqual(Check.look(d + "/보내도됨.txt"), .ok); XCTAssertEqual(Check.look(d + "/" + nfd("깨짐.txt")), .name)
    XCTAssertEqual(Check.look(d + "/깨짐.txt"), .name, "합친 이름으로 물어도 디스크에 적힌 대로 답해야 한다"); XCTAssertEqual(Check.look(d + "/없음.txt"), .unknown)
    if case .zip(let n) = Check.look(z) { XCTAssertGreaterThan(n, 3) } else { XCTFail() }
    var c = 0; XCTAssertEqual(Check.repair(z), .plain); XCTAssertEqual(Check.repair(d + "/" + nfd("자료")) { _ in c += 1 }, .ok); XCTAssertEqual(c, 4); XCTAssertEqual(Check.repair(d + "/" + nfd("깨짐.txt")), .ok)
    try! FileManager.default.createDirectory(atPath: d + "/box", withIntermediateDirectories: true); make(d + "/box/" + nfd("속.txt")); XCTAssertEqual(Check.look(d + "/box"), .inside(1))
  }
  func testZip() {
    let z = box(); setxattr(z, "test.keep", "1", 1, 0, 0)
    guard case .fixed(let n) = Zip.fix(z) else { return XCTFail() }
    XCTAssertGreaterThan(n, 40); XCTAssertEqual(Zip.fix(z), .fine); XCTAssertEqual(getxattr(z, "test.keep", nil, 0, 0, 0), 1)
    sh(["unzip", "-tq", z], d); sh(["ditto", "-x", "-k", z, d + "/out"], d)
    XCTAssertEqual(try! String(contentsOfFile: d + "/out/자료/보고서 7.txt", encoding: .utf8), String(repeating: "내용7", count: 500))
    sh(["python3", "-c", "import zipfile,sys,unicodedata as u;z=zipfile.ZipFile(sys.argv[1]);assert z.testzip() is None;assert all(i.flag_bits&0x800 and i.filename==u.normalize('NFC',i.filename) for i in z.infolist() if not i.filename.isascii())", z], d)
    XCTAssertFalse(names(d).contains { $0.hasSuffix(".jaso.tmp") })
  }
  func testZipLeavesOthers() throws {
    let z = box(3), whole = try Data(contentsOf: URL(fileURLWithPath: z))
    for (n, data) in [("cut.zip", whole.prefix(whole.count / 2)), ("text.zip", Data("그냥 글".utf8)), ("empty.zip", Data()), ("front.zip", Data("앞에 붙은 것".utf8) + whole)] {
      let p = d + "/" + n; try data.write(to: URL(fileURLWithPath: p)); XCTAssertEqual(Zip.fix(p), .notOurs, n); XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: p)), Data(data), n)
    }
    // 윈도우에서 만든 옛 압축(CP949)은 그대로 둔다
    let w = d + "/win.zip"
    sh(["python3", "-c", "import zipfile,sys;p=sys.argv[1];z=zipfile.ZipFile(p,'w');z.writestr('XXXX.txt','a');z.close();b=open(p,'rb').read();open(p,'wb').write(b.replace(b'XXXX',bytes([0xc7,0xd1,0xb1,0xdb])))", w], d)
    let old = try Data(contentsOf: URL(fileURLWithPath: w)); XCTAssertEqual(Zip.fix(w), .notOurs); XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: w)), old)
  }
  func testZipWhileWatching() {
    let e = Engine(roots: [d]); var got = 0; e.onZip = { _, n in got = n }; e.start(); usleep(400_000); let z = box(200)
    XCTAssertTrue(until { got > 0 }); XCTAssertEqual(Zip.fix(z), .fine)
    let w = d + "/받은.zip"; e.stop(); sh(["ditto", "-c", "-k", "--keepParent", d + "/자료", w], d); setxattr(w, "com.apple.metadata:kMDItemWhereFroms", "x", 1, 0, 0); XCTAssertTrue(Zip.isDownloaded(w)); XCTAssertFalse(Zip.isDownloaded(z))
  }
}
