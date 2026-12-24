import AppKit
import JasoCore
import SwiftUI

final class Board: ObservableObject {
  @Published var s = Sight()
  var say: (Ask) -> Void = { _ in }
  func say(_ w: String, _ p: [String] = [], _ on: Bool = false) { say(Ask(what: w, paths: p, on: on)) }
}

/// 창만 맡는 프로그램. 메뉴 막대 쪽이 보내 주는 대로 그리고, 누른 것을 되돌려 보낸다. 창을 다 닫으면 끝난다.
final class Panes: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let b = Board()
  var check: NSWindow?, prefs: NSWindow?, turn = 0, auto: CGFloat = 0
  func applicationDidFinishLaunching(_ n: Notification) {
    b.say = { FileHandle.standardOutput.write(line($0)) }
    lines(.standardInput, end: { exit(0) }) { d in
      if let s = try? JSONDecoder().decode(Sight.self, from: d) { DispatchQueue.main.async { self.got(s) } }
    }
    // 메뉴는 안 보이지만 단축키는 여기서 나온다
    let m = NSMenu(), i = NSMenuItem(), sub = NSMenu()
    sub.addItem(withTitle: "설정…", action: #selector(settings), keyEquivalent: ",")
    sub.addItem(withTitle: "창 닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    sub.addItem(withTitle: "창 닫기", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    i.submenu = sub
    m.addItem(i)
    NSApp.mainMenu = m
    b.say("ready")
  }
  func got(_ s: Sight) {
    if b.s != s { b.s = s; grow() }
    if s.turn != turn { turn = s.turn; show(s.page) }
  }
  @objc func settings() { show("settings") }
  func show(_ page: String) {
    let w: NSWindow
    if page == "settings" {
      w = prefs ?? make("설정", 460, 560, [.titled, .closable], NSHostingView(rootView: SettingsView(b: b)))
      prefs = w
    } else {
      w = check ?? make("전송 가능 여부 확인", 540, Self.tall(b.s), [.titled, .closable, .miniaturizable, .resizable], NSHostingView(rootView: CheckView(b: b) { [weak self] in self?.show("settings") }))
      if check == nil { auto = w.contentView?.frame.height ?? 0 }
      check = w
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    w.orderFrontRegardless()
  }
  /// 파일이 없을 때 빈 창이 크게 뜨지 않게 내용만큼만 연다
  static func tall(_ s: Sight) -> CGFloat {
    let l = [s.asked, s.made, s.bad, s.fixed].filter { !$0.isEmpty }
    return min(640, max(280, 192 + l.reduce(0) { $0 + 38 + CGFloat($1.count) * 50 } + (s.asked.isEmpty ? 0 : CheckView.notes(s.asked).isEmpty ? 16 : 56) + (s.made.isEmpty ? 0 : 36) + CGFloat(s.stuck.count) * 15))
  }
  /// 파일이 늘면 위쪽은 그대로 두고 아래로 늘린다. 줄이지는 않고, 쓰는 사람이 크기를 바꿨으면 건드리지 않는다
  func grow() {
    guard let w = check, let v = w.contentView, abs(v.frame.height - auto) < 1 else { return }
    let h = Self.tall(b.s)
    guard h > auto else { return }
    var f = w.frame
    f.origin.y -= h - auto; f.size.height += h - auto
    if let low = w.screen?.visibleFrame.minY, f.minY < low { f.origin.y = low }
    auto = h
    w.setFrame(f, display: true)
  }
  func make(_ t: String, _ x: CGFloat, _ y: CGFloat, _ s: NSWindow.StyleMask, _ v: NSView) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: x, height: y), styleMask: s, backing: .buffered, defer: false)
    w.title = t
    w.contentView = v
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.center()
    return w
  }
  func windowWillClose(_ n: Notification) {
    if n.object as? NSWindow === check { check = nil; b.say("done") } else { prefs = nil }
    if check == nil, prefs == nil { DispatchQueue.main.async { exit(0) } }
  }
  func application(_ a: NSApplication, open urls: [URL]) { b.say("ask", urls.map(\.path)); show("check") }
}

struct CheckView: View {
  @ObservedObject var b: Board
  var settings: () -> Void = {}
  @State var over = false
  var s: Sight { b.s }
  var body: some View {
    VStack(spacing: 0) {
      head.padding(20)
      drop.padding(.horizontal, 20).padding(.bottom, 6)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) { // 보이는 줄만 그린다
          if !s.asked.isEmpty { sending }
          part("고칠 파일", s.bad)
          if s.count > s.bad.count, s.bad.count >= 200 { Text("외에도 \(s.count - s.bad.count)개 더 있어요. 모두 고치기를 누르면 같이 고쳐요.").foregroundStyle(.secondary).padding(.vertical, 10) }
          part("최근 고친 파일", s.fixed)
        }.padding(.horizontal, 20).padding(.bottom, 12)
      }
      Divider()
      HStack {
        Text(s.watching.isEmpty ? "자동으로 고치는 폴더가 없어요" : "자동으로 고치는 폴더: \(s.watching)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 12)
        Button("설정", action: settings)
      }.padding(.horizontal, 20).padding(.vertical, 10)
    }
    .frame(minWidth: 480, minHeight: 280)
    .dropDestination(for: URL.self) { u, _ in b.say("ask", u.map(\.path)); return true } isTargeted: { over = $0 }
  }
  var head: some View {
    let n = s.count, blind = s.watching.isEmpty, unsure = s.asked.contains { ![.ok, .plain].contains($0.verdict) }
    let mark: (String, Color) = n > 0 ? ("exclamationmark.circle.fill", .red) : s.paused || blind ? ("pause.circle.fill", .secondary) : unsure ? ("questionmark.circle.fill", .secondary) : ("checkmark.circle.fill", .green)
    let title = n > 0 ? "전송 전에 고칠 파일이 \(n)개 있어요" : s.paused ? "일시 정지 중이에요" : blind ? "자동으로 고치는 폴더가 없어요" : unsure ? "한 번 더 볼 파일이 있어요" : "고칠 파일이 없어요"
    let no = s.stuck.count
    let sub = n > 0 && no > 0 ? "\(no)개는 고치지 못했어요. 아래에서 이유를 확인해 주세요." : n > 0 ? "맥에서는 똑같아 보여도 윈도우에서는 아래처럼 보여요." : s.paused ? "새로 저장하는 파일 이름을 고치지 않고 있어요." : blind ? "설정에서 폴더를 골라 주세요." : unsure ? "아래 목록에서 확인해 주세요." : "새로 저장하는 파일은 바로 고쳐 드려요."
    return HStack(alignment: .center, spacing: 14) {
      Image(systemName: mark.0).font(.system(size: 36)).foregroundStyle(mark.1).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.title2.bold())
        Text(sub).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 8)
      if n > 0 { Button("모두 고치기") { b.say("fixAll") }.keyboardShortcut(.defaultAction).controlSize(.large) }
      else if s.paused { Button("다시 시작") { b.say("resume") }.keyboardShortcut(.defaultAction).controlSize(.large) }
    }
  }
  var drop: some View {
    HStack(spacing: 12) {
      Text(over ? "놓으면 바로 확인해요" : "전송할 파일을 여기에 끌어다 놓으세요")
      Spacer(minLength: 8)
      Button("파일 고르기…", action: choose)
    }
    .padding(.horizontal, 16).padding(.vertical, 14)
    .background(RoundedRectangle(cornerRadius: 8).fill(over ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
  }
  func choose() {
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.canChooseDirectories = true
    p.prompt = "확인"
    if p.runModal() == .OK { b.say("ask", p.urls.map(\.path)) }
  }
  /// 끌어다 놓은 파일. 확인하고 바로 압축까지 만들 수 있다
  @ViewBuilder var sending: some View {
    let zipOnly = s.asked.count == 1 && s.asked[0].path.lowercased().hasSuffix(".zip")
    if !s.made.isEmpty {
      title("만든 압축 파일")
      ForEach(lines("만든", s.made)) { l in let r = l.row; line(r).onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: r.path)) ?? NSItemProvider() }; Divider() }
      Text("카톡 창에 바로 끌어다 놓아도 돼요. 원래 파일은 그대로 있어요.").foregroundStyle(.secondary).padding(.vertical, 8)
    }
    HStack {
      title("확인한 파일")
      Spacer()
      if s.packing { ProgressView().controlSize(.small); Text("압축하는 중이에요").foregroundStyle(.secondary) }
      else if !zipOnly { Button("압축 파일 만들기") { b.say("pack") } }
    }.padding(.top, s.made.isEmpty ? 0 : 6)
    if let n = s.note { Text(n).foregroundStyle(.red).padding(.bottom, 6) }
    ForEach(lines("확인", s.asked)) { l in line(l.row); Divider() }
    let l = Self.notes(s.asked)
    if !l.isEmpty { VStack(alignment: .leading, spacing: 4) { ForEach(l, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) } }.padding(.vertical, 8) }
  }
  static let chrome = "크롬에서 올릴 때는 크롬 확장 프로그램이 있어야 해요.", zip = "맥 메일 앱, 팀즈, 텔레그램은 압축 파일로 전송하세요."
  /// 이름이 정상이어도 전송하면서 다시 깨뜨리는 앱이 있다. 한글이 없는 파일뿐이면 적지 않는다
  static func notes(_ l: [Row]) -> [String] {
    var dir: ObjCBool = false
    guard l.contains(where: { $0.verdict != .plain || (FileManager.default.fileExists(atPath: $0.path, isDirectory: &dir) && dir.boolValue) }) else { return [] }
    return [chrome, l.count == 1 && l[0].path.lowercased().hasSuffix(".zip") ? "맥 메일 앱, 팀즈, 텔레그램은 압축 파일 이름을 영어로 바꿔서 전송하세요." : zip]
  }
  func title(_ t: String) -> some View { Text(t).font(.headline).padding(.top, 14).padding(.bottom, 4).accessibilityAddTraits(.isHeader) }
  @ViewBuilder func part(_ t: String, _ rows: [Row]) -> some View {
    if !rows.isEmpty {
      title(t)
      ForEach(lines(t, rows)) { l in line(l.row); Divider() }
    }
  }
  /// 같은 파일이 두 목록에 있으면 창이 예전 줄을 그대로 옮겨 그린다. 고친 파일이 빨갛게 남지 않게 목록마다 다른 번호를 준다
  struct Line: Identifiable { let id: [String], row: Row }
  func lines(_ part: String, _ rows: [Row]) -> [Line] { rows.map { Line(id: [part, $0.path], row: $0) } }
  func line(_ r: Row) -> some View {
    HStack(spacing: 10) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: r.path)).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(r.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
        if let w = s.why(r) { Text(Self.why(w)).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        else { Text(words(r)).font(.callout).foregroundStyle(r.verdict.bad ? .red : .secondary).lineLimit(1).truncationMode(.middle) }
      }
      Spacer(minLength: 8)
      if r.verdict == .ok || r.verdict == .plain { Label { Text("전송 가능") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } }
      Button("폴더 열기") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: r.path)]) }.accessibilityLabel("\(r.name) 폴더 열기")
      if r.verdict.bad { Button("고치기") { b.say("fix", [r.path]) }.accessibilityLabel("\(r.name) 고치기") }
    }.padding(.vertical, 7).contentShape(Rectangle()).help(Hangul.joined((r.path as NSString).abbreviatingWithTildeInPath))
  }
  static func why(_ s: Stuck) -> String {
    switch s {
    case .taken: return "같은 이름의 파일이 이미 있어서 못 고쳤어요"
    case .file: return "잠겨 있어서 못 고쳤어요. Finder의 정보 가져오기에서 잠금을 해제해 주세요"
    case .folder: return "폴더가 잠겨 있어서 못 고쳤어요. 폴더 잠금부터 해제해 주세요"
    case .right: return "이름을 바꿀 권한이 없어서 못 고쳤어요"
    case .disk: return "읽기 전용 디스크라서 못 고쳤어요"
    case .zip: return "이 압축 파일은 고칠 수 없었어요. 압축을 풀고 다시 압축해 주세요"
    case .other(let n): return "못 고쳤어요. 설정의 문제 신고로 알려 주세요 (오류 \(n))"
    }
  }
  func words(_ r: Row) -> String {
    switch r.verdict {
    case .name: return "윈도우에서는 " + Check.onWindows(r.name)
    case .zip(let n): return "압축 안에 깨지는 이름이 \(n)개 있어요"
    case .inside(let n): return "폴더 안에 깨지는 이름이 \(n)개 있어요"
    case .ok: return "한글 이름이 정상이에요"
    case .plain: return "한글이 없는 이름이라 깨지지 않아요"
    case .usb: return "윈도우에 꽂으면 괜찮아요. 메일로는 압축해서 전송하세요"
    case .old: return "이 디스크에서는 못 고쳐요. 압축해서 전송하세요"
    case .packed: return "압축 안에 든 이름은 볼 수 없었어요"
    case .unknown: return "확인하지 못했어요"
    }
  }
}

struct SettingsView: View {
  @ObservedObject var b: Board
  static let colors: [(Int, String, Color)] = [(6, "빨강", .red), (7, "주황", .orange), (5, "노랑", .yellow), (2, "초록", .green), (4, "파랑", .blue), (3, "보라", .purple), (1, "회색", .gray)]
  var s: Sight { b.s }
  func on(_ w: String, _ v: Bool) -> Binding<Bool> { Binding(get: { v }, set: { b.say(w, [], $0) }) }
  var body: some View {
    Form {
      Section {
        ForEach(s.spots) { f in
          HStack {
            if f.own {
              Text(f.name)
              Text((f.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
              Spacer(minLength: 8)
              if f.blocked { Button("권한 설정") { b.say("privacy") } }
              Button("제거") { b.say("folder", [f.path], false) }.accessibilityLabel("\(f.name) 목록에서 제거")
            } else {
              Toggle(isOn: Binding(get: { f.on }, set: { b.say("folder", [f.path], $0) })) { Text(f.name) }
              if f.blocked { Button("권한 설정") { b.say("privacy") } }
            }
          }
        }
        Button("폴더 추가…", action: add)
      } header: { Text("자동으로 고칠 폴더") }
      Section {
        Toggle(isOn: on("dots", s.dots)) { Text("깨지는 파일에 점 붙이기"); Text("Finder에서 파일 이름 옆에 보여요. 이름을 고치거나 앱을 끄면 없어져요.") }
        if s.dots {
          LabeledContent("점 색") {
            HStack(spacing: 8) { ForEach(Self.colors, id: \.0) { c in
              Button { b.say("color", ["\(c.0)"]) } label: {
                Circle().fill(c.2).frame(width: 16, height: 16).padding(3).overlay(Circle().strokeBorder(Color.primary.opacity(s.color == c.0 ? 0.8 : 0), lineWidth: 1.5)).contentShape(Circle())
              }.buttonStyle(.plain).help(c.1).accessibilityLabel(c.1).accessibilityAddTraits(s.color == c.0 ? .isSelected : [])
            } }
          }
        }
        Toggle(isOn: on("zips", s.zips)) { Text("맥에서 만든 압축 파일도 고치기"); Text("압축 안에 든 파일 이름을 고쳐요. 인터넷에서 받은 압축 파일은 그대로 둬요.") }
        Toggle(isOn: on("login", s.login)) { Text("로그인할 때 열기") }
      }
      if s.kept > 0 {
        Section {
          LabeledContent { Button("다시 고치기") { b.say("forget") } } label: { Text("되돌린 파일 \(s.kept)개"); Text("원래 이름으로 되돌린 파일은 고치지 않고 있어요.") }
        }
      }
      Section {
        if s.updates {
          Toggle(isOn: on("auto", s.auto)) { Text("새 버전 자동으로 설치") }
          LabeledContent("현재 버전 \(s.version)") { Button("업데이트 확인") { b.say("update") } }
        } else { LabeledContent("현재 버전", value: s.version) }
        LabeledContent { Button("문제 신고") { b.say("report") } } label: { Text("이상한 점이 있었나요?"); Text(verbatim: "help@seisalab.com으로 메일을 써요. 파일 이름은 넣지 않아요.") }
      }
    }.formStyle(.grouped).frame(minWidth: 460, minHeight: 420)
  }
  func add() {
    let p = NSOpenPanel()
    p.canChooseFiles = false
    p.canChooseDirectories = true
    p.prompt = "추가"
    if p.runModal() == .OK, let u = p.url { b.say("folder", [u.path], true) }
  }
}

/// 시험용: 화면을 그림으로 찍는다. Jaso --shot 폴더 그림.png [확인할 파일…]. 그림 이름에 dark, settings, made, paused, stuck(모두 고치기를 누른 뒤)을 넣으면 그 화면
func shot(_ a: [String]) {
  let b = Board(), n = (a[1] as NSString).lastPathComponent, prefs = n.contains("settings")
  var s = Sight()
  s.paused = n.contains("paused")
  s.bad = s.paused ? [] : Engine(roots: [a[0]]).bad().map(Row.init)
  s.asked = a.dropFirst(2).map(Row.init)
  if n.contains("stuck") { s.stuck = Engine(roots: [a[0]]).fixAll(); s.bad = Engine(roots: [a[0]]).bad().map(Row.init) }
  s.count = s.bad.count
  if n.contains("made"), case .made(let p, _) = Pack.make(Array(a.dropFirst(2))) { s.made = [Row(p)] }
  s.spots = Spot.usual.map { Spot(path: $0, on: true, own: false, blocked: false) }
  if prefs { s.spots.append(Spot(path: a[0], on: true, own: true, blocked: false)); s.kept = 2; s.updates = true }
  s.login = true; s.version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  b.s = s
  let v = prefs ? NSHostingView(rootView: AnyView(SettingsView(b: b))) : NSHostingView(rootView: AnyView(CheckView(b: b).background(Color(nsColor: .windowBackgroundColor))))
  v.frame = prefs ? NSRect(x: 0, y: 0, width: 460, height: 660) : NSRect(x: 0, y: 0, width: 540, height: Panes.tall(s))
  let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
  w.appearance = NSAppearance(named: n.contains("dark") ? .darkAqua : .aqua)
  w.contentView = v
  RunLoop.main.run(until: Date() + 1)
  let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
  v.cacheDisplay(in: v.bounds, to: r)
  try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
}
