import SwiftUI
import Combine
import UIKit

@MainActor
final class CardSwipeFeedback: ObservableObject {
    static let shared = CardSwipeFeedback()
    @Published private(set) var horizontalOffset: CGFloat = 0
    var intensity: Double {
        let progress = min(Double(abs(horizontalOffset)) / 220, 1)
        return 0.8 * progress * sqrt(progress)
    }
    func update(offset: CGFloat) { horizontalOffset = offset }
    func clear() { horizontalOffset = 0 }
}

/// Reject vertical pans before recognition so the enclosing ScrollView can handle them.
private struct HorizontalPanGesture: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let onChange: (CGSize) -> Void
    let onEnd: (CGSize) -> Void
    let onCancel: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        recognizer.cancelsTouchesInView = false
        recognizer.isEnabled = enabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        // Window coordinates remain stable as the card moves under the finger.
        let translation = recognizer.translation(in: nil)
        let offset = CGSize(width: translation.x, height: translation.y)
        switch recognizer.state {
        case .began, .changed: onChange(offset)
        case .ended: onEnd(offset)
        case .cancelled, .failed: onCancel()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return CardSwipeIntent.isHorizontal(x: velocity.x, y: velocity.y)
        }
    }
}

private struct HorizontalCardSwipe: ViewModifier {
    let enabled: Bool
    let onSwipe: (Bool) -> Void
    @ObservedObject private var feedback = CardSwipeFeedback.shared
    @State private var intent = CardSwipeIntent()
    @State private var horizontalOffset: CGFloat = 0
    @State private var isExiting = false
    @State private var exitTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .offset(x: horizontalOffset)
            .rotationEffect(.degrees(Double(horizontalOffset / 24)))
            .gesture(HorizontalPanGesture(enabled: enabled,
                onChange: update, onEnd: finish, onCancel: { if !isExiting { reset() } }))
            .onChange(of: enabled) { _, active in if !active { reset() } }
            .onDisappear { reset() }
    }

    private func update(_ translation: CGSize) {
        guard enabled, !isExiting else { return }
        intent.update(x: translation.width, y: translation.height)
        if intent.axis == .horizontal {
            horizontalOffset = translation.width
            feedback.update(offset: horizontalOffset)
        }
    }

    private func finish(_ translation: CGSize) {
        guard enabled else { reset(); return }
        guard !isExiting else { return }
        intent.update(x: translation.width, y: translation.height)
        guard let decision = intent.decision(x: translation.width, y: translation.height) else {
            reset()
            return
        }
        isExiting = true
        let direction: CGFloat = decision == .like ? 1 : -1
        let distance = max(abs(translation.width) + 500, 1_000)
        withAnimation(.easeIn(duration: 0.22)) { horizontalOffset = direction * distance }
        exitTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(230)) } catch { return }
            guard !Task.isCancelled else { return }
            exitTask = nil
            horizontalOffset = 0
            isExiting = false
            intent = CardSwipeIntent()
            feedback.clear()
            onSwipe(decision == .like)
        }
    }

    private func reset() {
        exitTask?.cancel()
        exitTask = nil
        intent = CardSwipeIntent()
        isExiting = false
        feedback.clear()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { horizontalOffset = 0 }
    }
}

extension View {
    func horizontalCardSwipe(enabled: Bool = true, onSwipe: @escaping (Bool) -> Void) -> some View {
        modifier(HorizontalCardSwipe(enabled: enabled, onSwipe: onSwipe))
    }
}
