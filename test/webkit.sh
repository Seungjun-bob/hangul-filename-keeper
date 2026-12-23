#!/bin/bash
# 사파리와 같은 엔진(웹킷)으로 파일을 올려 보고 서버에 어떤 이름이 닿는지 본다. 사파리는 건드리지 않는다. 사용: test/webkit.sh
cd "$(dirname "$0")/.."; T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || exit 1; trap 'rm -rf "$T"' EXIT
cat > "$T/w.swift" <<'X'
import AppKit
import Network
import WebKit
let dir = CommandLine.arguments[1], fm = FileManager.default
var pick: [URL] = [], got: ((String) -> Void)?
/// 폼으로 올린 것과 스크립트(fetch)로 올린 것의 파일 이름을 읽는 작은 서버
let l = try! NWListener(using: .tcp, on: .any)
l.newConnectionHandler = { c in
  c.start(queue: .main); var all = Data()
  func more() { c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, end, _ in
    all.append(d ?? Data()); let s = String(decoding: all, as: UTF8.self)
    guard let h = s.range(of: "\r\n\r\n") else { if !end { more() }; return }
    let len = s.lowercased().range(of: "content-length: ").map { Int(s[$0.upperBound...].prefix { $0.isNumber })! } ?? 0
    if s[h.upperBound...].utf8.count < len, !end { more(); return }
    if s.hasPrefix("POST"), let a = s.range(of: "filename=\""), let b = s[a.upperBound...].firstIndex(of: "\"") { got?(String(s[a.upperBound..<b])) }
    let p = "<meta charset=utf-8><form method=post action=/form enctype=multipart/form-data><input type=file name=f></form>"
    c.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(p.utf8.count)\r\nConnection: close\r\n\r\n\(p)".utf8), completion: .contentProcessed { _ in c.cancel() })
  } }
  more()
}
final class D: NSObject, WKUIDelegate { func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) { completionHandler(pick) } }
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 200)), d = D(); w.uiDelegate = d; l.start(queue: .main)
func spin(_ s: Double, _ ok: () -> Bool = { false }) { let e = Date() + s; while Date() < e, !ok() { RunLoop.main.run(until: Date() + 0.05) } }
spin(2) { l.port != nil && l.port!.rawValue != 0 }
let form = { (s: String) in s.unicodeScalars.elementsEqual(s.precomposedStringWithCanonicalMapping.unicodeScalars) ? "합쳐짐" : "풀어짐" }
for (kind, disk) in [("고친 파일", "견적서 최종.txt".precomposedStringWithCanonicalMapping), ("안 고친 파일", "발표 자료.txt".decomposedStringWithCanonicalMapping)] {
  let folder = dir + (kind == "고친 파일" ? "/a" : "/b"); mkdir(folder, 0o755); close(open(folder + "/" + disk, O_CREAT | O_WRONLY, 0o644))
  pick = [try! fm.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)[0]]
  for (way, js) in [("폼으로 올리기", "document.forms[0].submit()"), ("스크립트로 올리기", "(()=>{const f=new FormData();f.append('f',document.querySelector('input').files[0]);fetch('/x',{method:'POST',body:f})})()")] {
    var name: String?; got = { name = $0 }
    w.load(URLRequest(url: URL(string: "http://127.0.0.1:\(l.port!.rawValue)/")!)); spin(8) { !w.isLoading && w.url != nil }; spin(0.3)
    w.evaluateJavaScript("document.querySelector('input').click()"); spin(1); w.evaluateJavaScript(js); spin(5) { name != nil }
    print(kind == "고친 파일" ? (name.map(form) == "합쳐짐" ? "통과" : "실패") : "참고", kind, way, "→ 서버에 닿은 이름", name.map(form) ?? "안 옴")
  }
}
exit(0)
X
swiftc "$T/w.swift" -o "$T/w" 2>&1 | grep error; "$T/w" "$T"
