import SwiftUI
import AnivibeCore

/// Полноэкранный плеер. Открывается через `fullScreenCover` со страницы тайтла.
struct PlayerScreen: View {
    let request: PlaybackRequest
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var model: PlayerViewModel?
    @State private var pip = PictureInPictureModel()
    @State private var playbackAccountID: String?
    @State private var isClosing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                PlayerContent(model: model, pip: pip, close: close)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            if model == nil {
                playbackAccountID = env.session.user?.id
                let settings = env.settings
                let vm = PlayerViewModel(request: request, registry: env.registry, library: env.library,
                                         accountID: env.session.user?.id, autoplayNext: { request.sharedWatch == nil && settings.autoplayNextEpisode })
                model = vm
                if AppFeatures.sharedWatchingEnabled, let context = request.sharedWatch, let service = env.communityService {
                    let coordinator = SharedWatchCoordinator(model: vm, context: context, service: service, session: env.session)
                    vm.useSharedSpeed()
                    vm.sharedWatch = coordinator
                    coordinator.start()
                }
                vm.start()
            }
        }
        .onChange(of: env.session.user?.id) { _, id in
            if model != nil, id != playbackAccountID { close() }
        }
        .onDisappear {
            model?.teardown()
            pip.detach()
        }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        Task { @MainActor in
            await model?.finishPlayback()
            pip.detach()
            OrientationHelper.request(.portrait)
            dismiss()
        }
    }
}

private struct PlayerContent: View {
    @Bindable var model: PlayerViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let pip: PictureInPictureModel
    let close: () -> Void

    @State private var controls = PlaybackControlsState()
    @State private var showSettings = false
    @State private var webPlayback: WebPlaybackRequest?
    private var controlsVisible: Bool { controls.isVisible }
    private var interactionBlocked: Bool {
        scenePhase != .active || webPlayback != nil || showSettings || showSources || showEpisodes ||
            model.isScrubbing || model.isBuffering || model.phase != .ready
    }
    @State private var hideTask: Task<Void, Never>?
    @State private var showSources = false
    @State private var showEpisodes = false
    @State private var jumpFeedback: JumpFeedback?
    @State private var controlsWereVisibleBeforeTap = false
    @State private var revealedByTap: UUID?

    private struct JumpFeedback: Identifiable {
        let id = UUID()
        let jump: PlaybackJump
    }

    var body: some View {
        ZStack {
            PlayerLayerView(player: model.player, pip: pip, gestures: PlayerSurfaceGestures(
                tap: handleSurfaceTap, doubleTap: handleSurfaceDoubleTap,
                holdBegan: beginSpeedBoost, holdEnded: model.endSpeedBoost))
                .ignoresSafeArea()
                .accessibilityAction { toggleControls() }
                .accessibilityLabel("Видео")
                .accessibilityAddTraits(.allowsDirectInteraction)

            phaseOverlay
            if let watch = model.sharedWatch {
                VStack {
                    Text(watch.message).font(.caption).foregroundStyle(.white)
                        .padding(10).background(.black.opacity(0.7), in: Capsule()).padding(.horizontal, 12)
                        .accessibilityLabel("Совместный просмотр: " + watch.message)
                    Spacer()
                    if let room = watch.room {
                        HStack {
                            Text("Участники: \(Int((room.member(room.hostId)?.watchedProgress ?? 0) * 100))% / \(Int((room.member(room.guestId)?.watchedProgress ?? 0) * 100))%")
                            Spacer()
                            Text("Вместе: \(Int(room.overlapProgress * 100))%")
                        }.font(.caption.monospacedDigit()).foregroundStyle(.white).padding(12).background(.black.opacity(0.65))
                    }
                }.padding(.top, 12).allowsHitTesting(false)
            }

            if controlsVisible || model.phase != .ready {
                PlayerControlsView(model: model, pip: pip, close: close,
                                   showEpisodes: { showEpisodes = true },
                                   showSettings: { showSettings = true },
                                   interacted: scheduleHide)
                    .allowsHitTesting(revealedByTap == nil)
                    .transition(.opacity)
            }

            if let feedback = jumpFeedback {
                let back = feedback.jump == .backward
                Label(back ? "−10 с" : "+10 с", systemImage: back ? "gobackward.10" : "goforward.10")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(.black.opacity(0.7), in: Capsule())
                    .frame(maxWidth: .infinity, alignment: back ? .leading : .trailing)
                    .padding(.horizontal, 20)
                    .offset(y: controlsVisible ? -56 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                    .task(id: feedback.id) {
                        do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                        guard jumpFeedback?.id == feedback.id else { return }
                        withAnimation(AppMotion.fade(reduceMotion: reduceMotion)) { jumpFeedback = nil }
                    }
            }

            if model.isSpeedBoosted {
                SpeedBoostIndicator()
                    .padding(.top, Theme.Spacing.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .transition(AppMotion.hudTransition(reduceMotion: reduceMotion))
            }

            if let countdown = model.nextEpisodeCountdown {
                NextEpisodeCard(countdown: countdown, next: model.episodeNumber + 1,
                                playNow: model.playNextEpisode, cancel: model.cancelCountdown)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(Theme.Spacing.xl)
                    .transition(AppMotion.panelTransition(reduceMotion: reduceMotion))
            }
        }
        .animation(AppMotion.fade(reduceMotion: reduceMotion), value: model.isSpeedBoosted)
        .sensoryFeedback(.impact(weight: .light), trigger: model.isSpeedBoosted) { _, active in active }
        .animation(AppMotion.fade(reduceMotion: reduceMotion, duration: 0.10), value: controlsVisible)
        .animation(AppMotion.panel(reduceMotion: reduceMotion), value: model.nextEpisodeCountdown != nil)
        .sheet(item: $webPlayback) { request in
            NavigationStack {
                WebPlayerView(url: request.url).background(Color.black)
                    .navigationTitle("Kodik · веб-плеер").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Закрыть") { webPlayback = nil } } }
                    .safeAreaInset(edge: .bottom) {
                        Text("Прогресс и настройки веб-плеера управляются Kodik; Anivibe не сохраняет их автоматически.")
                            .font(.footnote).padding(12).background(.regularMaterial)
                    }
            }.preferredColorScheme(.dark).presentationDetents([.large])
        }
        .sheet(isPresented: $showSettings) {
            VideoSettingsSheet(model: model).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSources) {
            SourcesSheet(model: model).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showEpisodes) {
            EpisodesSheet(model: model).presentationDetents([.medium, .large])
        }
        .onChange(of: model.isPlaying) { _, _ in scheduleHide(); model.sharedWatch?.playerStateChanged() }
        .onChange(of: model.isBuffering) { _, _ in model.sharedWatch?.playerStateChanged() }
        .onChange(of: model.isScrubbing) { _, _ in model.sharedWatch?.playerStateChanged() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.endSpeedBoost() }
            model.sharedWatch?.setActive(phase == .active && webPlayback == nil)
        }
        .onChange(of: webPlayback != nil) { _, open in model.sharedWatch?.setActive(!open && scenePhase == .active) }
        .onChange(of: interactionBlocked) { _, blocked in
            if blocked { model.endSpeedBoost() }
            scheduleHide()
        }
        .onChange(of: pip.isActive) { _, active in if active { model.endSpeedBoost() } }
        .task(id: revealedByTap) {
            guard let tap = revealedByTap else { return }
            do { try await Task.sleep(for: PlayerLayerView.doubleTapWindow) } catch { return }
            if revealedByTap == tap { revealedByTap = nil }
        }
        .onAppear { scheduleHide() }
        .onDisappear { hideTask?.cancel(); model.endSpeedBoost() }
    }

    @ViewBuilder private var phaseOverlay: some View {
        switch model.phase {
        case .searchingSources:
            PlayerStatusView(systemImage: nil, title: "Ищем источники…", message: "Серия \(model.episodeNumber)")
        case .preparing:
            PlayerStatusView(systemImage: nil, title: "Подготовка видео…", message: model.activeCandidate?.providerName)
        case .noSources:
            NoSourcesView(model: model, close: close)
        case .failed(let message):
            PlayerStatusView(systemImage: "exclamationmark.triangle", title: "Не удалось воспроизвести", message: message) {
                VStack(spacing: Theme.Spacing.m) {
                    if let url = model.kodikWebURL {
                        Button("Открыть веб-плеер Kodik") {
                            model.pauseForWebPlayer()
                            webPlayback = WebPlaybackRequest(url: url, title: model.anime.title.preferred, subtitle: model.selectedVoice)
                        }.buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
                    }
                    Button("Повторить", action: model.retry).buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
                    if !model.otherAvailableCandidates.isEmpty {
                        Button("Другой источник") { showSources = true }.buttonStyle(.bordered)
                    }
                }
            }
        case .ready:
            if model.isBuffering && !controlsVisible {
                ProgressView().controlSize(.large).tint(.white)
                    .accessibilityLabel("Буферизация")
            }
        }
    }

    private func handleSurfaceTap() {
        controlsWereVisibleBeforeTap = controlsVisible
        toggleControls()
        // Let the video receive a second tap even if controls appeared under the finger.
        revealedByTap = !controlsWereVisibleBeforeTap && controlsVisible && model.phase == .ready ? UUID() : nil
    }

    private func handleSurfaceDoubleTap(_ direction: PlaybackJump) {
        revealedByTap = nil
        guard scenePhase == .active, model.phase == .ready, !model.isSpeedBoosted,
              !pip.isActive, webPlayback == nil, !showEpisodes, !showSettings, !showSources else { return }
        if controlsWereVisibleBeforeTap {
            controls.interact(at: Date(), blocked: interactionBlocked || !model.isPlaying)
            scheduleHide()
        } else {
            hideTask?.cancel()
            controls.hide()
        }
        model.jump(direction)
        jumpFeedback = JumpFeedback(jump: direction)
    }

    private func beginSpeedBoost() -> Bool {
        guard model.beginSpeedBoost(blockedByUI: interactionBlocked || pip.isActive) else { return false }
        hideTask?.cancel()
        controls.hide()
        return true
    }

    private func toggleControls() {
        hideTask?.cancel()
        controls.toggle(at: Date(), blocked: interactionBlocked)
        if controlsVisible { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        // A seek or a short rebuffer should not uncover hidden controls.
        if !controlsVisible, model.phase == .ready, model.isPlaying || model.isScrubbing || model.isBuffering { return }
        controls.interact(at: Date(), blocked: interactionBlocked || !model.isPlaying)
        guard !interactionBlocked, model.isPlaying else { return }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            controls.tick(at: Date(), playing: model.isPlaying, blocked: interactionBlocked)
        }
    }
}

private struct PlayerStatusView<Actions: View>: View {
    let systemImage: String?
    let title: String
    let message: String?
    @ViewBuilder var actions: () -> Actions

    init(systemImage: String?, title: String, message: String?, @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            if let systemImage {
                Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.white.opacity(0.8))
            } else {
                ProgressView().controlSize(.large).tint(.white)
            }
            Text(title).font(.headline).foregroundStyle(.white)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            }
            actions()
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 420)
    }
}

private struct NoSourcesView: View {
    let model: PlayerViewModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            Image(systemName: "film.stack").font(.largeTitle).foregroundStyle(.white.opacity(0.8))
            Text("Нет доступных источников").font(.headline).foregroundStyle(.white)
            Text("Для серии \(model.episodeNumber) ни один подключённый источник не подтвердил доступность видео.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(model.candidates) { c in
                    SourceStatusRow(candidate: c)
                }
                if model.candidates.isEmpty {
                    Text("Все источники отключены. Включите тестовые потоки или настройте свой источник в README.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
            }
            HStack {
                Button("Повторить", action: model.findSources).buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
                Button("Закрыть", action: close).buttonStyle(.bordered).tint(.white)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 460)
    }
}

struct SourceStatusRow: View {
    let candidate: SourceCandidate

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Image(systemName: candidate.availability.isAvailable ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(candidate.availability.isAvailable ? Theme.success : Theme.danger)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.providerName).font(.subheadline.weight(.semibold))
                if case .unavailable(let error) = candidate.availability {
                    Text(error.userMessage).font(.caption).foregroundStyle(.secondary)
                } else if candidate.isTestContent {
                    Text("Тестовое видео — не является серией аниме").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NextEpisodeCard: View {
    let countdown: Int
    let next: Int
    let playNow: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Серия \(next) через \(countdown) с").font(.headline)
            HStack {
                Button("Смотреть", action: playNow).buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
                Button("Отмена", action: cancel).buttonStyle(.bordered)
            }
        }
        .padding(Theme.Spacing.l)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
        .environment(\.colorScheme, .dark)
    }
}

enum OrientationHelper {
    @MainActor
    static func request(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }

    @MainActor
    static func toggle() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        request(scene.interfaceOrientation.isLandscape ? .portrait : .landscapeRight)
    }
}
