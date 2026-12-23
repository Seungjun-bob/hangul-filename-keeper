import AppKit
import SwiftUI

/// 맥 메일 앱 확장이 켜져 있는지 본다. 켜는 것은 쓰는 사람만 할 수 있어서 방법만 알려 준다
final class MailState: ObservableObject {
  static let id = "com.seisalab.hangulkeeper.mail"
  @Published var on: Bool?
  private var seen: NSObjectProtocol?
  init() {
    look()
    // 메일 설정에서 켜고 돌아오면 바로 바뀌게
    seen = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.look() }
  }
  deinit { seen.map(NotificationCenter.default.removeObserver) }
  func look() {
    DispatchQueue.global(qos: .userInitiated).async {
      let v = Self.check()
      DispatchQueue.main.async { if self.on != v { self.on = v } }
    }
  }
  /// 켜 둔 확장은 앞에 +가 붙는다
  static func check() -> Bool {
    let p = Process(), o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit"); p.arguments = ["-m", "-A", "-i", id]
    p.standardOutput = o; p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return false }
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return on(String(decoding: d, as: UTF8.self))
  }
  static func on(_ s: String) -> Bool { s.split(separator: "\n").contains { $0.hasPrefix("+") && $0.contains(id) } }
  static func openMail() {
    guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
    NSWorkspace.shared.openApplication(at: u, configuration: .init())
  }
}

/// 켜는 방법
struct MailGuide: View {
  @ObservedObject var mail: MailState
  var close: () -> Void
  func step(_ n: Int, _ t: Text) -> some View { HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(n)").monospacedDigit().foregroundStyle(.secondary); t.fixedSize(horizontal: false, vertical: true) } }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("맥 메일 앱에서 켜는 방법").font(.title3.bold())
      Text("맥 메일 앱은 전송하면서 한글 이름을 다시 깨뜨려요. 한 번만 켜 두면 전송할 때마다 고쳐 드려요.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      step(1, Text("메일 앱을 열고 화면 맨 위 메뉴에서 **메일 > 설정**을 누르세요."))
      step(2, Text("**확장 프로그램**을 누르고 **한글 파일명 지킴이**에 체크하세요."))
      step(3, Text("새 메일을 쓸 때 제목 옆에 \(Image(systemName: "checkmark.seal.fill"))가 보이면 켜진 거예요. 이 표시를 끄면 그 메일은 고치지 않아요."))
      Text("메일 내용은 저장하거나 다른 곳으로 보내지 않아요. 회사 인증서로 메일에 서명하거나 암호화하고 있다면 켜지 마세요.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        if mail.on == true { Label { Text("켜져 있어요") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } }
        Spacer()
        Button("닫기", action: close).keyboardShortcut(.cancelAction)
        Button("메일 열기") { MailState.openMail() }.keyboardShortcut(.defaultAction)
      }.padding(.top, 4)
    }.padding(20).frame(width: 420)
  }
}
