import AVFoundation
import SwiftUI
import UIKit
import Calibration

/// Live-Vorschau mit Overlay (Referenzpunkte, erkannte Spitzen).
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    /// Overlay-Punkte in Pufferkoordinaten (Pixel) + Puffergröße.
    var overlay: [OverlayMarker] = []
    var bufferSize: CGSize = CGSize(width: 1920, height: 1080)

    struct OverlayMarker: Identifiable, Hashable {
        enum Kind { case reference, tipConfirmed, tipReview }
        let id = UUID()
        let point: ImagePoint
        let kind: Kind
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ v: PreviewUIView, context: Context) {
        v.update(markers: overlay, bufferSize: bufferSize)
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private var markerLayers: [CAShapeLayer] = []

        func update(markers: [OverlayMarker], bufferSize: CGSize) {
            markerLayers.forEach { $0.removeFromSuperlayer() }
            markerLayers = markers.map { m in
                // Pufferkoordinaten → normalisierte Geräte-Koordinaten → Layer-Koordinaten
                let devicePoint = CGPoint(x: m.point.x / bufferSize.width, y: m.point.y / bufferSize.height)
                let p = previewLayer.layerPointConverted(fromCaptureDevicePoint: devicePoint)
                let l = CAShapeLayer()
                let r: CGFloat = m.kind == .reference ? 5 : 7
                l.path = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)).cgPath
                l.lineWidth = 2
                l.fillColor = UIColor.clear.cgColor
                l.strokeColor = switch m.kind {
                case .reference: UIColor.systemCyan.cgColor
                case .tipConfirmed: UIColor.systemGreen.cgColor
                case .tipReview: UIColor.systemOrange.cgColor
                }
                layer.addSublayer(l)
                return l
            }
        }
    }
}
