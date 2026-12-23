import AppKit

/// 확인 창과 설정 창은 따로 뜨는 프로그램이 그린다. 창을 닫으면 그 프로그램이 통째로 끝나서 메모리가 남지 않는다.
final class Panel {
  var heard: (Ask) -> Void = { _ in }, closed: () -> Void = {}
  private(set) var run: Process?
  private var inn: FileHandle?
  private let q = DispatchQueue(label: "jaso.panel")

  func start() {
    let p = Process(), a = Pipe(), b = Pipe()
    p.executableURL = Bundle.main.executableURL
    p.arguments = ["--window"]
    p.standardInput = a
    p.standardOutput = b
    p.terminationHandler = { [weak self] p in
      b.fileHandleForReading.readabilityHandler = nil
      DispatchQueue.main.async { if let s = self, s.run === p { s.run = nil; s.inn = nil; s.closed() } }
    }
    lines(b.fileHandleForReading) { [weak self] d in
      if let w = try? JSONDecoder().decode(Ask.self, from: d) { DispatchQueue.main.async { self?.heard(w) } }
    }
    do { try p.run(); run = p; inn = a.fileHandleForWriting } catch { NSSound.beep() }
  }
  func tell(_ s: Sight) {
    guard let h = inn else { return }
    q.async { try? h.write(contentsOf: line(s)) }
  }
  /// 창이 앞으로 나올 수 있게 자리를 내준다
  func yield() {
    if #available(macOS 14, *), let p = run, let a = NSRunningApplication(processIdentifier: p.processIdentifier) { NSApp.yieldActivation(to: a) }
  }
}
