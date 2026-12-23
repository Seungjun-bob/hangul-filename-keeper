import AppKit
import JasoCore

signal(SIGPIPE, SIG_IGN)
let args = CommandLine.arguments
// 시험용: Jaso --watch 폴더
if args.count == 3, args[1] == "--watch" {
  setbuf(stdout, nil)
  let e = Engine(roots: [args[2]])
  e.onFix = { print("이름", $0.after) }
  e.onZip = { print("압축", $0, $1) }
  guard e.start() else { exit(1) }
  print("시작")
  withExtendedLifetime(e) { dispatchMain() }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if args.count >= 4, args[1] == "--shot" { shot(Array(args.dropFirst(2))); exit(0) }
let me: NSApplicationDelegate = args.dropFirst().first == "--window" ? Panes() : Menu()
app.delegate = me
app.run()
