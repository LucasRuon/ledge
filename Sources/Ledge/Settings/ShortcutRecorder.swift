import AppKit
import SwiftUI

/// Click, press a key combination, done. Esc cancels; the × clears the shortcut.
struct ShortcutRecorder: View {
    @State private var hotkey: Hotkey? = Preferences.shared.hotkey
    @State private var recording = false
    @State private var monitor: Any?
    @State private var conflict = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: toggleRecording) {
                    Text(recording ? String(localized: "Type a shortcut…") : (hotkey?.label ?? String(localized: "None")))
                        .monospacedDigit()
                        .frame(minWidth: 120)
                }
                .buttonStyle(.glass)
                .tint(recording ? .accentColor : nil)
                if hotkey != nil, !recording {
                    Button {
                        save(nil)
                    } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Clear shortcut"))
                }
            }
            Text("Press twice to add the clipboard. Hold to restore removed items.")
                .font(.caption).foregroundStyle(.secondary)
            if conflict {
                Text("Another app already uses this shortcut.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggleRecording() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        conflict = false
        HotKeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                stop()
            } else if let key = Hotkey(event: event) {
                save(key)
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { HotKeyCenter.shared.resume() }
        recording = false
    }

    private func save(_ key: Hotkey?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        hotkey = key
        Preferences.shared.hotkey = key
        // The app delegate registers the new shortcut when defaults change; check the result here.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            conflict = key != nil && !HotKeyCenter.shared.isRegistered
        }
    }
}
