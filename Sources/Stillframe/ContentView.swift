import SwiftUI

struct ContentView: View {
    @ObservedObject var recorder: Recorder
    private let accent = Color(red: 0.23, green: 0.36, blue: 0.86)
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: "record.circle")
                        .font(.system(size: 38, weight: .medium)).foregroundStyle(accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your screen. Steady.").font(.largeTitle.bold())
                        Text("Local recordings, with room to zoom.").font(.title3).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")).font(.caption.weight(.semibold)).padding(7)
                        .background(.quaternary, in: Capsule())
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: $recorder.keepFullScreen) {
                            Text("Keep the entire screen").font(.title3.bold())
                        }.toggleStyle(.switch)
                        Text(recorder.keepFullScreen
                             ? "Keep your video at full-screen scale while you zoom in and out for yourself."
                             : "Record the screen using macOS’s standard capture mode. Accessibility Zoom may appear in the video when the pointer is included.")
                            .font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(8)
                }.disabled(recorder.busy)

                GroupBox("Recording") {
                    VStack(spacing: 16) {
                        Picker("Display", selection: $recorder.displayID) {
                            ForEach(recorder.displays) { display in
                                Text("\(display.name) · \(display.width) × \(display.height)").tag(display.id)
                            }
                        }
                        Picker("Resolution", selection: $recorder.quality) {
                            ForEach(RecordingQuality.allCases) { Text($0.rawValue).tag($0) }
                        }
                        HStack {
                            Picker("Frame rate", selection: $recorder.fps) {
                                Text("30 fps").tag(30)
                                Text("60 fps").tag(60)
                            }
                            Picker("Codec", selection: $recorder.hevc) {
                                Text("HEVC").tag(true)
                                Text("H.264").tag(false)
                            }
                        }
                        Toggle("Show the pointer in the recording", isOn: $recorder.showCursor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Native resolution preserves display detail. HEVC saves space; H.264 offers wider compatibility. Full-screen mode uses high-bitrate local encoding.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(10)
                }.disabled(recorder.busy)

                GroupBox("Audio") {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker("Microphone", selection: $recorder.microphoneID) {
                            Text("No microphone").tag("")
                            ForEach(recorder.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                        }
                        Toggle("Include Mac system audio", isOn: $recorder.systemAudio)
                        Text("Use headphones when recording a microphone and Mac audio together to avoid echo.")
                            .font(.callout).foregroundStyle(.secondary)
                    }.padding(10)
                }.disabled(recorder.busy)

                GroupBox("Save to") {
                    HStack(spacing: 12) {
                        Image(systemName: "folder").font(.title2).foregroundStyle(accent).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(recorder.folder?.lastPathComponent ?? "Choose a recording folder").fontWeight(.medium)
                            Text(recorder.folder?.path ?? "Each recording gets its own file. Nothing is uploaded.")
                                .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button("Choose…") { recorder.chooseFolder() }.disabled(recorder.busy)
                    }.padding(10)
                }

                if let error = recorder.errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Recording needs attention", systemImage: "exclamationmark.triangle").fontWeight(.semibold)
                        Text(error).textSelection(.enabled)
                        Button("Open Screen Recording Settings") { recorder.openPrivacy() }
                    }.padding().frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Circle().fill(recorder.phase == .recording ? Color.red : Color.secondary).frame(width: 8, height: 8)
                            Text(recorder.status).fontWeight(.medium)
                        }
                        if let start = recorder.startedAt {
                            Text(start, style: .timer).monospacedDigit().font(.title2)
                        } else {
                            Text("⌘⇧R to start or stop").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if recorder.phase == .preparing || recorder.phase == .finishing {
                        ProgressView().controlSize(.small)
                    }
                    Button {
                        Task {
                            if recorder.phase == .recording { await recorder.stop() }
                            else { await recorder.start() }
                        }
                    } label: {
                        Label(recorder.phase == .recording ? "Stop & Save" : "Start Recording", systemImage: recorder.phase == .recording ? "stop.fill" : "record.circle")
                            .fontWeight(.semibold).padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(recorder.phase == .recording ? .red : accent)
                    .disabled(recorder.phase == .preparing || recorder.phase == .finishing || recorder.displays.isEmpty)
                }
                if recorder.lastRecording != nil {
                    Button("Show saved recording in Finder", systemImage: "arrow.up.right.square") { recorder.revealRecording() }
                }
                HStack {
                    Button("Refresh displays & microphones") { recorder.refreshDevices() }.disabled(recorder.busy)
                    Spacer()
                    Text("Stop anytime from the menu bar.").foregroundStyle(.secondary)
                }.font(.callout)
            }.padding(28)
        }
        .frame(minWidth: 620, minHeight: 720)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
