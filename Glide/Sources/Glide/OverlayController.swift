import AppKit
import GlideCore
import SwiftUI

@MainActor
final class OverlayController {
    private var window: NSWindow?
    private weak var model: AppModel?

    func bind(model: AppModel) {
        self.model = model
    }

    func show() {
        guard let model else { return }
        if window == nil {
            window = makeWindow(model: model)
        }
        window?.orderFrontRegardless()
    }

    func hideAnnotationsWindowIfIdle() {
        // The overlay stays available while Glide is running so annotations remain visible.
    }

    private func makeWindow(model: AppModel) -> NSWindow {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let window = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hasShadow = false
        window.contentView = NSHostingView(rootView: OverlayView(model: model))
        window.setFrame(screen.frame, display: true)
        return window
    }
}

struct OverlayView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(model.annotations) { annotation in
                    annotationMark(annotation, in: proxy.size)
                }
                if let cursor = model.ghostCursor {
                    Circle()
                        .stroke(Color.cyan, lineWidth: 3)
                        .frame(width: 22, height: 22)
                        .position(x: cursor.x - (NSScreen.main?.frame.minX ?? 0), y: proxy.size.height - (cursor.y - (NSScreen.main?.frame.minY ?? 0)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func annotationMark(_ annotation: Annotation, in size: CGSize) -> some View {
        let x = CGFloat(CoordinateMap.clamp(annotation.normalizedX)) / CoordinateMap.grid * size.width
        let y = CGFloat(CoordinateMap.clamp(annotation.normalizedY)) / CoordinateMap.grid * size.height
        ZStack {
            if annotation.style != "caption" {
                Circle()
                    .stroke(Color.orange, lineWidth: 4)
                    .frame(width: 54, height: 54)
            }
            Text(annotation.label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.72), in: Capsule())
                .offset(y: annotation.style == "caption" ? 0 : 40)
        }
        .position(x: x, y: y)
    }
}
