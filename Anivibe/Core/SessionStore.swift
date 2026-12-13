import SwiftUI
import AnivibeCore

/// Состояние авторизации и синхронизации. Без настроенного Supabase — локальный режим.
@Observable
@MainActor
final class SessionStore {
    enum SyncReason { case manual, launch, foreground, background, localChange }

    private(set) var user: AuthUser?
    private(set) var isBusy = false
    private(set) var isSyncing = false
    private(set) var lastSync: Date?
    private(set) var lastSyncMessage: String?
    var errorMessage: String?
    var infoMessage: String?
    private(set) var pendingConfirmationEmail: String?
    @ObservationIgnored private var oauth: GoogleOAuthCoordinator?

    private let auth: SupabaseAuthClient?
    private let sync: SupabaseSyncService?
    private let library: LibraryStore
    let collections: CollectionsStore
    let tierList: TierListStore
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var needsAnotherSync = false

    var isBackendConfigured: Bool { auth != nil }
    var isSignedIn: Bool { user != nil }

    init(auth: SupabaseAuthClient?, sync: SupabaseSyncService?, library: LibraryStore, collections: CollectionsStore, tierList: TierListStore) {
        self.auth = auth
        self.sync = sync
        self.library = library
        self.collections = collections
        self.tierList = tierList
        library.onLocalChange = { [weak self] in self?.scheduleSync() }
        collections.onLocalChange = { [weak self] in self?.scheduleSync() }
        tierList.onLocalChange = { [weak self] in self?.scheduleSync() }
    }

    func restore() async {
        guard let auth else { return }
        user = await auth.currentSession?.user
        do { try await activateStorage(userID: user?.id) }
        catch {
            library.hideVisibleOnAccountFailure(); collections.clearVisibleOnAccountFailure(); tierList.clearVisibleOnAccountFailure()
            errorMessage = "Не удалось открыть данные аккаунта. Исходные файлы сохранены."; user = nil; return
        }
        await syncIfNeeded(reason: .launch)
    }

    func signIn(email: String, password: String) async {
        await perform {
            let session = try await self.auth!.signIn(email: email, password: password)
            try await self.activateStorage(userID: session.user.id)
            self.user = session.user
            await self.syncIfNeeded(reason: .manual)
        }
    }

    func signUp(email: String, password: String) async {
        await perform {
            do {
                let session = try await self.auth!.signUp(email: email, password: password)
                try await self.activateStorage(userID: session.user.id)
                self.user = session.user
                await self.syncIfNeeded(reason: .manual)
            } catch AuthError.confirmationRequired {
                self.pendingConfirmationEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                self.infoMessage = "Проверьте почту и введите код подтверждения. Повторная отправка ограничена сервером."
            }
        }
    }

    func verifySignupCode(code: String) async {
        guard let email = pendingConfirmationEmail else { return }
        await perform {
            let session = try await self.auth!.verifySignupCode(email: email, code: code)
            try await self.activateStorage(userID: session.user.id)
            self.user = session.user; self.pendingConfirmationEmail = nil
            await self.syncIfNeeded(reason: .manual)
        }
    }
    func resendSignupCode() async {
        guard let email = pendingConfirmationEmail else { return }
        await perform { try await self.auth!.resendSignupCode(email: email); self.infoMessage = "Если отправка разрешена, новый код придёт на почту." }
    }
    func signInGoogle() async {
        await perform {
            let coordinator = GoogleOAuthCoordinator(); self.oauth = coordinator
            defer { self.oauth = nil }
            let result = try await coordinator.authorize { redirect, challenge in
                await self.auth!.googleAuthorizationURL(redirectURL: redirect, challenge: challenge)
            }
            let session = try await self.auth!.exchangeOAuthCode(result.code, verifier: result.verifier)
            try await self.activateStorage(userID: session.user.id)
            self.user = session.user
            await self.syncIfNeeded(reason: .manual)
        }
    }

    func recover(email: String) async {
        await perform {
            try await self.auth!.recoverPassword(email: email)
            self.infoMessage = "Если аккаунт существует, на \(email) отправлено письмо для восстановления."
        }
    }

    func signOut() async {
        guard let auth, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        debounceTask?.cancel()
        await auth.signOut()
        user = nil
        AvatarImageLoader.shared.reset()
        do { try await activateStorage(userID: nil) }
        catch { library.hideVisibleOnAccountFailure(); collections.clearVisibleOnAccountFailure(); tierList.clearVisibleOnAccountFailure(); errorMessage = "Не удалось восстановить локальные данные. Файлы не изменены." }
        lastSync = nil
        lastSyncMessage = nil
    }

    func syncIfNeeded(reason: SyncReason) async {
        guard let sync, let account = user?.id else { return }
        if isSyncing { needsAnotherSync = true; return }
        isSyncing = true
        defer {
            isSyncing = false
            if needsAnotherSync { needsAnotherSync = false; scheduleSync() }
        }
        var finished: [String] = []
        var failures: [String] = []
        do {
            try await syncSection("Библиотека", finished: &finished, failures: &failures) {
                let report = try await sync.sync()
                guard user?.id == account else { throw CancellationError() }
                lastSync = report.finishedAt
            }
            await library.refresh()
            guard user?.id == account else { return }

            try await syncSection("Папки", finished: &finished, failures: &failures) {
                let local = try collections.recordsForSync(accountID: account)
                let remote = try await sync.syncCollections(local, expectedUserID: account)
                guard user?.id == account else { throw CancellationError() }
                try collections.mergeRemote(remote, accountID: account)
            }
            try await syncSection("Тир-листы", finished: &finished, failures: &failures) {
                let local = try tierList.payloadForSync(accountID: account)
                let remote = try await sync.syncTierList(local, expectedUserID: account)
                guard user?.id == account else { throw CancellationError() }
                try tierList.mergeRemote(remote, accountID: account)
            }
            guard user?.id == account else { return }
            if !finished.isEmpty {
                failures.insert("Синхронизировано — " + finished.joined(separator: ", ").lowercased() + ".", at: 0)
            }
            lastSyncMessage = failures.joined(separator: "\n")
        } catch let error as AuthError {
            guard user?.id == account else { return }
            if error == .sessionExpired || error == .notSignedIn {
                user = nil
                lastSync = nil
                AvatarImageLoader.shared.reset()
                do { try await activateStorage(userID: nil) } catch {
                    library.hideVisibleOnAccountFailure()
                    collections.clearVisibleOnAccountFailure()
                    tierList.clearVisibleOnAccountFailure()
                }
            }
            lastSyncMessage = error.userMessage
        } catch {
            // An account change or task cancellation supersedes this attempt.
        }
    }

    private func syncSection(_ name: String, finished: inout [String], failures: inout [String],
                             work: () async throws -> Void) async throws {
        try Task.checkCancellation()
        do {
            try await work()
            finished.append(name)
        } catch let error as AuthError {
            throw error
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? APIError) == .cancelled {
                throw CancellationError()
            }
            let detail: String
            if let rest = error as? SupabaseSyncService.RESTError { detail = rest.userMessage }
            else if let api = error as? APIError { detail = api.userMessage }
            else { detail = "Проверьте локальное хранилище." }
            failures.append("\(name) — не удалось синхронизировать. \(detail)")
        }
    }

    private func activateStorage(userID: String?) async throws {
        // Prepare destination folders before changing either visible account store.
        let prepared = try collections.prepareAccount(userID)
        let preparedTier = try tierList.prepareAccount(userID)
        try await library.repository.switchAccount(userID: userID)
        collections.activate(prepared, userID: userID)
        tierList.activate(preparedTier, userID: userID)
        library.allowAccountStorage()
        AvatarImageLoader.shared.reset()
        await library.refresh()
        lastSync = library.snapshot.lastSyncAt
        lastSyncMessage = nil
    }

    /// Изменения библиотеки отправляются пачкой через 8 секунд тишины.
    private func scheduleSync() {
        guard sync != nil, user != nil else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.debounceTask = nil
            await self.syncIfNeeded(reason: .localChange)
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) async {
        guard !isBusy else { return }
        guard auth != nil else { errorMessage = "Backend не настроен."; return }
        isBusy = true
        errorMessage = nil
        infoMessage = nil
        defer { isBusy = false }
        do { try await work() } catch let e as AuthError {
            if e == .confirmationRequired { infoMessage = e.userMessage } else { errorMessage = e.userMessage }
        } catch let e as APIError {
            errorMessage = e.userMessage
        } catch {
            errorMessage = "Не удалось выполнить действие."
        }
    }
}
