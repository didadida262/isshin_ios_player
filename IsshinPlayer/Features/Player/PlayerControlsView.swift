import SwiftUI
import UIKit

/// Foreground in-player overlay controls.
/// Important: do NOT put a full-screen `onTapGesture` under the buttons —
/// SwiftUI will often steal the play/pause taps.
struct PlayerControlsView: View {
    @Bindable var viewModel: PlayerViewModel
    var isFullscreen: Bool = false
    @State private var visible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var gestureSeekBase: TimeInterval = 0
    @State private var gestureSeekDelta: TimeInterval = 0
    @State private var isGestureSeeking = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if visible {
                    topBar
                        .transition(.opacity)
                }

                // Middle stage: tap toggles chrome; fullscreen also horizontal-pan seeks.
                middleStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if visible {
                    VStack(spacing: 8) {
                        centerTransport
                        bottomBar
                    }
                    .transition(.opacity)
                }
            }

            if isGestureSeeking {
                seekHUD
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, isFullscreen ? 20 : 8)
        .padding(.vertical, isFullscreen ? 12 : 8)
        .safeAreaPadding(.top, isFullscreen ? 4 : 0)
        .safeAreaPadding(.bottom, isFullscreen ? 4 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.15), value: visible)
        .animation(.easeInOut(duration: 0.12), value: isGestureSeeking)
        .onAppear {
            visible = true
            hideTask?.cancel()
        }
        .onChange(of: isFullscreen) { _, fullscreen in
            visible = true
            hideTask?.cancel()
            if !fullscreen {
                cancelGestureSeekIfNeeded()
            }
        }
        .onChange(of: viewModel.isPlaying) { _, playing in
            if playing {
                scheduleAutoHide()
            } else {
                visible = true
                hideTask?.cancel()
            }
        }
        .onChange(of: viewModel.isSeeking) { _, seeking in
            if seeking {
                visible = true
                hideTask?.cancel()
            } else if viewModel.isPlaying {
                scheduleAutoHide()
            }
        }
        .onChange(of: viewModel.currentItem?.id) { _, _ in
            visible = true
            hideTask?.cancel()
            cancelGestureSeekIfNeeded()
        }
    }

    @ViewBuilder
    private var middleStage: some View {
        Color.clear
            .contentShape(Rectangle())
            .overlay {
                if isFullscreen {
                    FullscreenSeekGestureView(
                        onTap: { toggleVisible() },
                        onSeekBegan: { beginGestureSeek() },
                        onSeekChanged: { translationX, width in
                            updateGestureSeek(translationX: translationX, width: width)
                        },
                        onSeekEnded: { translationX, width in
                            endGestureSeek(translationX: translationX, width: width)
                        }
                    )
                }
            }
            .onTapGesture {
                guard !isFullscreen else { return }
                toggleVisible()
            }
    }

    private var seekHUD: some View {
        let delta = gestureSeekDelta
        let sign = delta >= 0 ? "+" : "−"
        let absolute = abs(delta)
        return VStack(spacing: 8) {
            Image(systemName: delta >= 0 ? "forward.fill" : "backward.fill")
                .font(.system(size: 22, weight: .semibold))
            Text("\(sign)\(formatDelta(absolute))")
                .font(.system(size: 28, weight: .bold).monospacedDigit())
            Text("\(formatTime(viewModel.currentTime)) / \(formatTime(viewModel.duration))")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Text(viewModel.currentItem?.title ?? "Isshin")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                .lineLimit(1)

            Spacer(minLength: 8)

            Menu {
                ForEach(PlaybackRate.allCases) { rate in
                    Button {
                        viewModel.setRate(rate)
                        bumpInteraction()
                    } label: {
                        HStack {
                            Text(rate.label)
                            if abs(viewModel.playbackRate - rate.rawValue) < 0.01 {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(currentRateLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial.opacity(0.9))
                    .clipShape(Capsule())
            }

            if viewModel.currentItem?.mediaKind != .audio {
                Button {
                    viewModel.startPiP()
                    bumpInteraction()
                } label: {
                    Image(systemName: viewModel.pipManager.isActive ? "pip.exit" : "pip.enter")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.ultraThinMaterial.opacity(0.9))
                        .clipShape(Circle())
                }
            }

            Button {
                if isFullscreen {
                    viewModel.exitFullscreen()
                } else {
                    viewModel.enterFullscreen()
                }
                bumpInteraction()
            } label: {
                Image(systemName: isFullscreen
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial.opacity(0.9))
                    .clipShape(Circle())
            }
            .accessibilityLabel(isFullscreen ? "退出全屏" : "全屏播放")
        }
    }

    private var centerTransport: some View {
        HStack(spacing: 36) {
            Button {
                viewModel.playPrevious()
                bumpInteraction()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .disabled(!viewModel.hasPrevious && viewModel.currentTime <= 3)
            .opacity((!viewModel.hasPrevious && viewModel.currentTime <= 3) ? 0.35 : 1)

            Button {
                viewModel.togglePlayPause()
                bumpInteraction()
            } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(.ultraThinMaterial))
                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                    .contentShape(Circle())
            }

            Button {
                viewModel.playNext()
                bumpInteraction()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .disabled(!viewModel.hasNext)
            .opacity(viewModel.hasNext ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { min(viewModel.currentTime, max(viewModel.duration, 0.1)) },
                    set: { viewModel.updateSeekPreview($0) }
                ),
                in: 0...(max(viewModel.duration, 0.1)),
                onEditingChanged: { editing in
                    if editing {
                        viewModel.beginSeek()
                        bumpInteraction()
                    } else {
                        viewModel.endSeek(to: viewModel.currentTime)
                        bumpInteraction()
                    }
                }
            )
            .tint(Theme.brandBlue)

            HStack {
                Text(formatTime(viewModel.currentTime))
                Spacer()
                Text(formatTime(viewModel.duration))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
        }
        .padding(.vertical, 4)
    }

    private var currentRateLabel: String {
        PlaybackRate.allCases.first { abs($0.rawValue - viewModel.playbackRate) < 0.01 }?.label ?? "1x"
    }

    private func toggleVisible() {
        visible.toggle()
        if visible {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func bumpInteraction() {
        visible = true
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        guard viewModel.isPlaying else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, viewModel.isPlaying, !viewModel.isSeeking else { return }
            await MainActor.run { visible = false }
        }
    }

    // MARK: - Fullscreen scrub gesture

    private func beginGestureSeek() {
        gestureSeekBase = viewModel.currentTime
        gestureSeekDelta = 0
        isGestureSeeking = true
        visible = true
        hideTask?.cancel()
        viewModel.beginSeek()
    }

    private func updateGestureSeek(translationX: CGFloat, width: CGFloat) {
        let target = gestureSeekTarget(translationX: translationX, width: width)
        gestureSeekDelta = target - gestureSeekBase
        viewModel.updateSeekPreview(target)
    }

    private func endGestureSeek(translationX: CGFloat, width: CGFloat) {
        let target = gestureSeekTarget(translationX: translationX, width: width)
        gestureSeekDelta = target - gestureSeekBase
        isGestureSeeking = false
        viewModel.endSeek(to: target)
        bumpInteraction()
    }

    private func cancelGestureSeekIfNeeded() {
        guard isGestureSeeking else { return }
        isGestureSeeking = false
        // Commit whatever preview time we last showed rather than leaving seek mid-flight.
        viewModel.endSeek(to: viewModel.currentTime)
    }

    /// Full-width pan maps to up to 2 minutes (or whole clip if shorter).
    private func gestureSeekTarget(translationX: CGFloat, width: CGFloat) -> TimeInterval {
        let duration = max(viewModel.duration, 0.1)
        let span = min(duration, 120)
        let ratio = Double(translationX / max(width, 1))
        return max(0, min(duration, gestureSeekBase + ratio * span))
    }

    private func formatTime(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let total = Int(value.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func formatDelta(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let total = Int(value.rounded())
        if total >= 60 {
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        return "\(total)s"
    }
}

/// Horizontal scrub over the fullscreen stage. Only begins when the pan is
/// clearly horizontal so taps and vertical motion stay free.
private struct FullscreenSeekGestureView: UIViewRepresentable {
    var onTap: () -> Void
    var onSeekBegan: () -> Void
    var onSeekChanged: (_ translationX: CGFloat, _ width: CGFloat) -> Void
    var onSeekEnded: (_ translationX: CGFloat, _ width: CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false

        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap)
        )
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        context.coordinator.pan = pan
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: FullscreenSeekGestureView
        weak var pan: UIPanGestureRecognizer?
        private var isSeeking = false

        init(parent: FullscreenSeekGestureView) {
            self.parent = parent
        }

        @objc func handleTap() {
            guard !isSeeking else { return }
            parent.onTap()
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let width = max(pan.view?.bounds.width ?? 1, 1)
            let translationX = pan.translation(in: pan.view).x

            switch pan.state {
            case .began:
                isSeeking = true
                parent.onSeekBegan()
                parent.onSeekChanged(translationX, width)
            case .changed:
                guard isSeeking else { return }
                parent.onSeekChanged(translationX, width)
            case .ended, .cancelled, .failed:
                guard isSeeking else { return }
                isSeeking = false
                parent.onSeekEnded(translationX, width)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            // Require a clearly horizontal intent so taps / vertical flicks stay free.
            return abs(velocity.x) > abs(velocity.y) * 1.35
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer is UITapGestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Let the pan claim the touch once it begins; tap waits.
            gestureRecognizer is UITapGestureRecognizer && otherGestureRecognizer === pan
        }
    }
}
