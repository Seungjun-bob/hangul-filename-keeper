import XCTest
@testable import JasoCore

/// 메일 원본에서 첨부 이름만 바뀌는지. 다 보낸 뒤에는 되돌릴 수 없으니 본문과 첨부가 그대로인 것까지 본다
final class MailTests: XCTestCase {
  func nfd(_ s: String) -> String { s.decomposedStringWithCanonicalMapping }
  func mail(_ part: String, nl: String = "\n") -> Data { Data(("From: a@b.c\nSubject: t\nContent-Type: multipart/mixed;\n\tboundary=\"Apple-Mail=_1\"\n\n--Apple-Mail=_1\nContent-Type: text/plain; charset=utf-8\n\n" + nfd("본문은 그대로 name=\"가나\"") + "\n--Apple-Mail=_1\n" + part + "\n\nAAAA\nBBBB==\n--Apple-Mail=_1--\n").replacingOccurrences(of: "\n", with: nl).utf8) }
  func pct(_ s: String) -> String { s.utf8.map { String(format: "%%%02X", $0) }.joined() }
  func b64(_ s: String) -> String { "=?utf-8?B?" + Data(s.utf8).base64EncodedString() + "?=" }
  func text(_ d: Data) -> String { String(decoding: d, as: UTF8.self) }
  func has(_ d: Data, _ s: String) -> Bool { d.range(of: Data(s.utf8)) != nil }

  func testFixesBothHeaders() {
    let n = nfd("견적서.xlsx")
    for nl in ["\n", "\r\n"] {
      let m = mail("Content-Disposition: attachment;\n\tfilename*0*=utf-8''\(pct(String(n.unicodeScalars.prefix(4))));\n\tfilename*1*=\(pct(String(String.UnicodeScalarView(n.unicodeScalars.dropFirst(4)))))\nContent-Type: application/x;\n\tx-unix-mode=0644;\n\tname=\"\(b64(n))\"\nContent-Transfer-Encoding: base64", nl: nl), r = MailNames.fix(m)
      XCTAssertEqual(r.count, 1); XCTAssertTrue(has(r.data, "filename*=utf-8''" + pct("견적서") + ".xlsx")); XCTAssertTrue(has(r.data, "name=\"" + b64("견적서.xlsx") + "\"")); XCTAssertTrue(has(r.data, "x-unix-mode=0644"))
      XCTAssertTrue(has(r.data, nfd("본문은 그대로 name=\"가나\"")), "본문은 풀어진 글자까지 그대로"); XCTAssertTrue(has(r.data, "AAAA\(nl)BBBB==\(nl)--Apple-Mail=_1--")); XCTAssertEqual(text(r.data).contains("\r\n"), nl == "\r\n")
      if nl == "\r\n" { XCTAssertEqual(text(r.data).replacingOccurrences(of: "\r\n", with: "").contains("\n"), false, "줄바꿈이 섞이지 않는다") }
      XCTAssertEqual(MailNames.fix(r.data).count, 0, "고친 것을 또 고치지 않는다")
    }
  }
  func testLeavesOthersUntouched() {
    for h in ["Content-Disposition: attachment; filename=\"report.pdf\"", "Content-Disposition: attachment;\n\tfilename*=utf-8''\(pct("견적서.xlsx"))", "Content-Type: a/b; name=\"=?euc-kr?B?sKE=?=\"", "Content-Disposition: attachment; filename*=utf-8''%E1%8", "Content-Disposition: attachment; filename=\"\(nfd("cafe\u{301}.txt"))\"", "Content-Type: message/rfc822\n\nContent-Disposition: attachment; filename=\"\(nfd("전달.txt"))\""] {
      let m = mail(h), r = MailNames.fix(m); XCTAssertEqual(r.count, 0, h); XCTAssertEqual(r.data, m, h)
    }
    let s = Data("Content-Type: multipart/signed; boundary=x\n\n--x\nContent-Disposition: attachment; filename=\"\(nfd("서명.txt"))\"\n\n--x--\n".utf8); XCTAssertEqual(MailNames.fix(s).data, s, "서명한 메일은 건드리면 서명이 깨진다")
  }
  /// 아무렇게나 망가진 메일을 줘도 멈추지 않고, 고칠 것이 없으면 그대로 돌려준다
  func testBrokenMailIsSafe() {
    let m = mail("Content-Disposition: attachment; filename=\"\(nfd("값싼 닭볶음.hwp"))\""); var g = SystemRandomNumberGenerator()
    for i in 0..<3000 { var b = [UInt8](m); if i % 2 == 0 { b = Array(b.prefix(Int.random(in: 0...b.count, using: &g))) }; for _ in 0..<6 where !b.isEmpty { b[Int.random(in: 0..<b.count, using: &g)] = .random(in: 0...255, using: &g) }; let r = MailNames.fix(Data(b)); if r.count == 0 { XCTAssertEqual(r.data, Data(b)) } }
    XCTAssertEqual(MailNames.fix(Data()).count, 0)
  }
  /// 진짜 메일 앱이 만든 원본. MAIL_RAW에 파일을 주면 본다
  func testRealMail() throws {
    guard let p = ProcessInfo.processInfo.environment["MAIL_RAW"] else { throw XCTSkip("원본 없음") }
    let d = try Data(contentsOf: URL(fileURLWithPath: p)), t = Date(), r = MailNames.fix(d); print("고친 첨부", r.count, "걸린 시간", Date().timeIntervalSince(t)); try r.data.write(to: URL(fileURLWithPath: p + ".fixed"))
  }
}
