import SwiftUI
import AppKit

@main
struct StillframeApp: App {
    @StateObject private var recorder = Recorder()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("Stillframe", id: "recorder") {
            ContentView(recorder: recorder)
                .onAppear { delegate.recorder = recorder }
        }
        .defaultSize(width: 650, height: 780)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .newItem) {
                Button(recorder.phase == .recording ? "Stop Recording" : "Start Recording") {
                    Task { if recorder.phase == .recording { await recorder.stop() } else { await recorder.start() } }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(recorder.phase == .preparing || recorder.phase == .finishing)
            }
        }
        MenuBarExtra {
            RecordingMenu(recorder: recorder)
        } label: {
            Image(systemName: recorder.busy ? "record.circle.fill" : "record.circle")
                .accessibilityLabel(recorder.busy ? "Stillframe recording controls" : "Stillframe")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var recorder: Recorder?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder, recorder.busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A recording is still in progress"
        alert.informativeText = "Stop the recording and wait for it to finish saving before quitting."
        alert.addButton(withTitle: "Keep Stillframe Open")
        alert.runModal()
        return .terminateCancel
    }
}

struct RecordingMenu: View {
    @ObservedObject var recorder: Recorder
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(recorder.status)
        if recorder.phase == .recording {
            Button("Stop and Save") { Task { await recorder.stop() } }
        }
        Button("Show Stillframe") {
            openWindow(id: "recorder")
            NSApp.activate(ignoringOtherApps: true)
        }
        if recorder.lastRecording != nil {
            Button("Show Last Recording in Finder") { recorder.revealRecording() }
        }
    }
}
