import SwiftUI
import DartScoring
import GameEngine
import DartDetection

struct GameView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: GameSession
    let useCamera: Bool

    @State private var showCamera = true
    @State private var showReview = false
    @State private var showBoardPicker = false

    var body: some View {
        VStack(spacing: 12) {
            header
            ScoreboardView(state: session.state)
            if useCamera { cameraPanel }
            visitStrip
            if let hint = session.checkoutHint {
                Text("Checkout: " + hint.map(\.description).joined(separator: " · "))
                    .font(.headline.monospaced())
                    .foregroundStyle(.green)
            }
            Spacer(minLength: 0)
            if session.state.isFinished {
                winnerBanner
            } else {
                ManualEntryPad(onSegment: session.enterManually, onBoard: { showBoardPicker = true })
            }
            controls
        }
        .padding()
        .task {
            guard useCamera else { return }
            await services.startDetection()
            if let p = services.pipeline { session.attach(p) }
        }
        .onDisappear {
            session.detach()
            services.stopDetection()
        }
        .sheet(isPresented: $showReview) {
            ReviewQueueView(session: session)
        }
        .sheet(isPresented: $showBoardPicker) {
            NavigationStack {
                DartboardView { point, segment in
                    session.enterManually(segment)
                    showBoardPicker = false
                    _ = point
                }
                .padding()
                .navigationTitle("Treffer antippen")
                .toolbar { Button("Abbrechen") { showBoardPicker = false } }
            }
            .presentationDetents([.large])
        }
    }

    private var header: some View {
        HStack {
            Button("Beenden", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
            Spacer()
            Text(modeTitle).font(.headline)
            Spacer()
            Button {
                showReview = true
            } label: {
                Label("\(session.reviewQueue.pendingReviewCount)", systemImage: "exclamationmark.bubble")
            }
            .tint(session.reviewQueue.pendingReviewCount > 0 ? .orange : .secondary)
            .disabled(session.reviewQueue.entries.isEmpty)
        }
    }

    private var modeTitle: String {
        let s = session.state
        let mode = switch s.settings.mode {
        case .x01(let x): "\(x.startScore)"
        case .cricket: "Cricket"
        }
        return "\(mode) · Set \(s.setNumber) · Leg \(s.legNumber)"
    }

    @ViewBuilder
    private var cameraPanel: some View {
        switch services.availability {
        case .notStarted:
            ProgressView("Kamera und KI werden gestartet …")
        case .unavailable(let msg):
            Label(msg, systemImage: "camera.badge.ellipsis")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .ready:
            DisclosureGroup(isExpanded: $showCamera) {
                if let camera = services.camera {
                    CameraPreviewView(session: camera.session, overlay: overlayMarkers)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            } label: {
                CalibrationBadge(status: session.calibrationStatus, message: session.detectionMessage, inferenceMS: session.lastInferenceMS)
            }
        }
    }

    private var overlayMarkers: [CameraPreviewView.OverlayMarker] {
        let refs = (session.calibrationStatus?.referencePoints ?? []).map {
            CameraPreviewView.OverlayMarker(point: $0.image, kind: .reference)
        }
        let tips = session.visitDetections.map {
            CameraPreviewView.OverlayMarker(point: $0.imagePoint, kind: $0.status == .autoConfirmed ? .tipConfirmed : .tipReview)
        }
        return refs + tips
    }

    private var visitStrip: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                let darts = session.state.currentVisitDarts
                Text(i < darts.count ? darts[i].segment.description : "–")
                    .font(.title3.monospaced().bold())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var winnerBanner: some View {
        VStack {
            Text("🏆 \(session.state.players[session.state.winner ?? 0].name) gewinnt!")
                .font(.title.bold())
            Button("Zurück") { dismiss() }.buttonStyle(.borderedProminent)
        }
    }

    private var controls: some View {
        HStack {
            Button("Rückgängig", systemImage: "arrow.uturn.backward") { session.undo() }
            Spacer()
            Button("Aufnahme beenden", systemImage: "forward.end") { session.endVisit() }
                .disabled(session.state.isFinished)
        }
        .buttonStyle(.bordered)
    }
}

struct CalibrationBadge: View {
    let status: CalibrationStatus?
    let message: String?
    let inferenceMS: Double

    var body: some View {
        HStack {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading) {
                Text(title).font(.subheadline.bold())
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(String(format: "%.0f ms", inferenceMS)).font(.caption.monospaced()).foregroundStyle(.secondary)
        }
    }

    private var color: Color {
        switch status?.quality?.verdict {
        case .good: .green
        case .acceptable: .yellow
        case .insufficient: .red
        case nil: .gray
        }
    }

    private var title: String {
        guard let s = status, s.calibration != nil else { return "Scheibe wird gesucht" }
        switch s.quality?.verdict {
        case .good: return "Kalibriert"
        case .acceptable: return "Kalibriert (eingeschränkt)"
        case .insufficient: return "Position ungeeignet"
        case nil: return "Kalibrierung …"
        }
    }
}
