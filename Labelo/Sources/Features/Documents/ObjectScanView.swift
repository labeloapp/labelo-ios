import QuickLook
import RealityKit
import RoomPlan
import SwiftUI

/// Walk around a thing, and get a model of it that other 3D apps can open.
struct ObjectScanView: View {
    @State private var run = ToolRun()
    @State private var isScanning = false
    @State private var model: URL?
    @State private var shown: URL?

    var body: some View {
        ToolPage(title: "3D scan of an object", purpose: "Walk slowly around something on a table and get a 3D model of it. Best with matte things between the size of a mug and a chair.", run: run) {
            if let model {
                Button("Look at the model", systemImage: "cube") { shown = model }.buttonStyle(.big(.filled))
                ShareLink(item: model) { Label("Save or share", systemImage: "square.and.arrow.up") }.buttonStyle(.big(.outlined))
            }
            #if targetEnvironment(simulator)
            Text(Self.needs).font(.title3)
            #else
            if ObjectCaptureSession.isSupported {
                Button(run.isWorking ? "Building the model. This takes a few minutes…" : "Start", systemImage: "cube.transparent") { isScanning = true }
                    .buttonStyle(.big(model == nil ? .filled : .outlined))
                    .disabled(run.isWorking)
            } else {
                Text(Self.needs).font(.title3)
            }
            #endif
        }
        .quickLookPreview($shown)
        #if !targetEnvironment(simulator)
        .fullScreenCover(isPresented: $isScanning) {
            ObjectCamera { folder in
                isScanning = false
                guard let folder else { return }
                run {
                    model = try await Self.build(folder)
                    return "The model is ready."
                }
            }
        }
        #endif
    }

    private static let needs = "This needs an iPhone Pro, because it measures with LiDAR."

    #if !targetEnvironment(simulator)
    private static func build(_ folder: URL) async throws -> URL {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = URL.temporaryDirectory.appending(path: "Object \(Int(Date.now.timeIntervalSince1970)).usdz")
        let session = try PhotogrammetrySession(input: folder)
        try session.process(requests: [.modelFile(url: file)])
        for try await output in session.outputs {
            switch output {
            case .processingComplete: return file
            case .requestError, .processingCancelled: throw NFCProblem.other(title: "The model didn’t work out", advice: "Try again with more light, and move more slowly.")
            default: break
            }
        }
        return file
    }
    #endif
}

#if !targetEnvironment(simulator)
private struct ObjectCamera: View {
    let finished: (URL?) -> Void
    @State private var session = ObjectCaptureSession()
    @State private var folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    @State private var canFinish = false

    var body: some View {
        ObjectCaptureView(session: session)
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    Text(advice).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("Cancel") { session.cancel(); leave(nil) }.buttonStyle(.big(.outlined))
                        switch session.state {
                        case .ready: Button("Continue") { _ = session.startDetecting() }.buttonStyle(.big(.filled))
                        case .detecting: Button("Start") { session.startCapturing() }.buttonStyle(.big(.filled))
                        case .capturing: Button("Finish") { session.finish() }.buttonStyle(.big(.filled)).disabled(session.numberOfShotsTaken < 20)
                        default: EmptyView()
                        }
                    }
                }
                .foregroundStyle(Theme.ink)
                .padding(20)
                .background(Theme.paper)
            }
            .task {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                session.start(imagesDirectory: folder)
            }
            .onChange(of: session.state) { _, state in
                switch state {
                case .completed: finished(folder)
                case .failed: leave(nil)
                default: break
                }
            }
    }

    private func leave(_ result: URL?) {
        try? FileManager.default.removeItem(at: folder)
        finished(result)
    }

    private var advice: String {
        switch session.state {
        case .ready: "Point at the object, so that it is in the middle."
        case .detecting: "Drag the box until the whole object is inside."
        case .capturing: session.userCompletedScanPass ? "You went all the way round. Finish, or go round again from higher up." : "Walk slowly around it. \(session.numberOfShotsTaken) pictures so far."
        case .finishing: "Saving the pictures…"
        default: "Getting ready…"
        }
    }
}
#endif

struct RoomScanView: View {
    @State private var run = ToolRun()
    @State private var isScanning = false
    @State private var model: URL?
    @State private var shown: URL?

    var body: some View {
        ToolPage(title: "3D plan of a room", purpose: "Walk through a room and get a model with its walls, doors, windows and furniture, all to size.", run: run) {
            if let model {
                Button("Look at the plan", systemImage: "cube") { shown = model }.buttonStyle(.big(.filled))
                ShareLink(item: model) { Label("Save or share", systemImage: "square.and.arrow.up") }.buttonStyle(.big(.outlined))
            }
            if RoomCaptureSession.isSupported {
                Button(model == nil ? "Start" : "Scan another", systemImage: "square.split.bottomrightquarter") { isScanning = true }
                    .buttonStyle(.big(model == nil ? .filled : .outlined))
            } else {
                Text("This needs an iPhone Pro, because it measures with LiDAR.").font(.title3)
            }
        }
        .quickLookPreview($shown)
        .fullScreenCover(isPresented: $isScanning) {
            RoomCamera { room in
                isScanning = false
                guard let room else { return }
                run {
                    let file = URL.temporaryDirectory.appending(path: "Room \(Int(Date.now.timeIntervalSince1970)).usdz")
                    try room.export(to: file)
                    model = file
                    return "The plan is ready."
                }
            }
        }
    }
}

private struct RoomCamera: View {
    let finished: (CapturedRoom?) -> Void
    @State private var isFinishing = false

    var body: some View {
        Camera(isFinishing: isFinishing, finished: finished)
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button("Cancel") { finished(nil) }.buttonStyle(.big(.outlined))
                    Button(isFinishing ? "Building the plan…" : "Finish") { isFinishing = true }.buttonStyle(.big(.filled)).disabled(isFinishing)
                }
                .padding(20)
                .background(Theme.paper)
            }
    }

    private struct Camera: UIViewRepresentable {
        let isFinishing: Bool
        let finished: (CapturedRoom?) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }
        func makeUIView(context: Context) -> RoomCaptureView {
            let view = RoomCaptureView(frame: .zero)
            view.captureSession.delegate = context.coordinator
            view.captureSession.run(configuration: .init())
            return view
        }
        func updateUIView(_ view: RoomCaptureView, context: Context) { if isFinishing { view.captureSession.stop() } }
        static func dismantleUIView(_ view: RoomCaptureView, coordinator: Coordinator) {
            coordinator.finished = { _ in }
            view.captureSession.stop()
        }
    }

    private final class Coordinator: NSObject, RoomCaptureSessionDelegate {
        var finished: (CapturedRoom?) -> Void
        init(finished: @escaping (CapturedRoom?) -> Void) { self.finished = finished }
        func captureSession(_ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?) {
            Task { @MainActor in
                finished(error == nil ? try? await RoomBuilder(options: [.beautifyObjects]).capturedRoom(from: data) : nil)
            }
        }
    }
}
