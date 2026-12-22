// HP 5MP HD host app. Modes:
//   HP5MPHD --agent        menu-bar app (default when started by the LaunchAgent or by double click)
//   HP5MPHD --activate     submit the system extension activation request, wait for the result
//   HP5MPHD --deactivate   submit the deactivation request
//   HP5MPHD --status       print the installed extension properties
import AppKit
import AVFoundation

let args = CommandLine.arguments.dropFirst()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

setvbuf(stdout, nil, _IOLBF, 0)

if let flag = args.first, ["--activate", "--deactivate", "--status"].contains(flag) {
    let action: ExtensionInstaller.Action = flag == "--activate" ? .activate : flag == "--deactivate" ? .deactivate : .status
    let installer = ExtensionInstaller(action: action) { code in exit(code) }
    DispatchQueue.main.async { installer.start() }
    // Give up waiting after 10 minutes (user approval can take a while).
    DispatchQueue.main.asyncAfter(deadline: .now() + 600) { print("timed out waiting"); exit(2) }
    app.run()
} else {
    // Single instance among menu-bar (agent) instances only. Counting every process with the
    // bundle id made the LaunchAgent copy exit when install.sh ran `--status` at the same moment
    // (exit 0, so KeepAlive SuccessfulExit=false never restarted it). An flock is held for the
    // process lifetime and released by the kernel on exit, so a crash never leaves a stale lock.
    let lockPath = NSTemporaryDirectory() + "com.hp5mphd.vcam.agent.lock"
    let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o600)
    if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 { exit(0) }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
