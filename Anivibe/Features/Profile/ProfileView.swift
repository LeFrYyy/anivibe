import SwiftUI
import AnivibeCore

/// All counters come from local or account data.
struct ProfileView: View {
    let openCollections: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(SessionStore.self) private var session
    @Environment(LibraryStore.self) private var library
    @State private var path = NavigationPath()
    @State private var social = SocialStore()
    @State private var editProfile = false
    @State private var confirmSignOut = false
    @State private var confirmImportFolders = false
    @State private var selectedListFilter: ProfileListFilter = .all

    private var currentProfile: UserProfile? {
        guard let profile = social.profile, profile.userID == session.user?.id else { return nil }
        return profile
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.xl) {
                    identity
                    if session.user != nil { socialState }
                    if session.user != nil && AppFeatures.communityEnabled {
                        NavigationLink { CommunityView() } label: {
                            HStack {
                                Label("Вместе в Anivibe", systemImage: "play.rectangle.on.rectangle").font(.headline)
                                Spacer()
                                if let hub = env.community.hub { Text("\(hub.balance) монет").font(.caption.monospacedDigit()).foregroundStyle(Theme.accent) }
                                Image(systemName: "chevron.right").font(.caption)
                            }.profilePanel()
                        }.buttonStyle(.plain)
                    }
                    quickStats
                    profileListsSection
                    TierListProfileCard()
                    libraryStats
                    if !session.isBackendConfigured { localMode }
                    else if session.user == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Ваш Anivibe — на всех устройствах").font(.headline)
                            Text("Войдите, чтобы синхронизировать библиотеку и прогресс.")
                                .font(.subheadline).foregroundStyle(Theme.textSecondary)
                            AuthFormView()
                        }.profilePanel()
                    } else { accountDetails }
                    NavigationLink { AboutView() } label: {
                        HStack {
                            Label("О приложении", systemImage: "info.circle")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        }.foregroundStyle(Theme.textSecondary).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .screenBackground()
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let user = session.user {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink { FriendsView(store: social, userID: user.id) } label: {
                            Image(systemName: "person.crop.circle.badge.magnifyingglass")
                        }.accessibilityLabel("Поиск пользователей и друзья")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Настройки")
                }
            }
            .navigationDestination(for: Anime.self) { AnimeDetailsView(anime: $0) }
            .navigationDestination(for: AnimeSnapshot.self) { AnimeDetailsView(snapshot: $0) }
            .navigationDestination(for: LibrarySection.self) { section in
                LibraryView(initialSection: section, embedded: true).id(section)
            }
            .task(id: session.user?.id) { await reloadProfile() }
            .refreshable { await reloadProfile() }
            .sheet(isPresented: $editProfile) {
                if let profile = currentProfile { ProfileEditorView(store: social, profile: profile) }
            }
            .onChange(of: session.user?.id) { _, _ in
                editProfile = false
                path = NavigationPath()
            }
            .confirmationDialog("Скопировать локальные папки?", isPresented: $confirmImportFolders, titleVisibility: .visible) {
                Button("Скопировать") { env.collections.importGuestFolders() }
                Button("Отмена", role: .cancel) {}
            } message: { Text("Папки будут добавлены к аккаунту и синхронизированы. Повторное копирование создаст дубликаты.") }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { Task { await session.signOut() } }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    private func reloadProfile() async {
        await social.load(service: env.socialService, userID: session.user?.id)
    }

    private var identity: some View {
        VStack(spacing: 20) {
            ProfileIdentityView(profile: currentProfile,
                fallbackName: session.user == nil ? "Мой Anivibe" : "Мой профиль",
                fallbackSubtitle: session.user == nil ? "Ваша личная история аниме" : "Настройте профиль под себя")
            if currentProfile != nil {
                Button { editProfile = true } label: {
                    Label("Редактировать профиль", systemImage: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered).tint(Theme.accent)
                .clipShape(Capsule())
            }
        }
        .padding(Theme.Spacing.xl)
        .background {
            ZStack {
                Theme.surface
                LinearGradient(colors: [Theme.accent.opacity(0.17), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                GeometryReader { proxy in
                    ForEach(0..<3, id: \.self) { i in
                        Ellipse()
                            .stroke(Theme.accent.opacity(0.12), lineWidth: 1)
                            .frame(width: proxy.size.width * 1.32, height: 110 + CGFloat(i * 42))
                            .rotationEffect(.degrees(-22))
                            .position(x: proxy.size.width * 0.53, y: 80)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    @ViewBuilder private var socialState: some View {
        if social.isLoading { ProgressView("Обновляем профиль…").font(.subheadline) }
        if let error = social.errorMessage {
            VStack(alignment: .leading, spacing: 12) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Theme.danger)
                Button("Повторить") { Task { await reloadProfile() } }.frame(minHeight: 44)
            }.profilePanel()
        }
    }

    private var quickStats: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            NavigationLink(value: LibrarySection.favorites) {
                ProfileMetric(value: library.snapshot.favorites.count, title: "Избранное", icon: "heart", tint: Theme.accent)
            }.buttonStyle(.plain)
            NavigationLink(value: LibrarySection.history) {
                ProfileMetric(value: library.snapshot.history.count, title: "Серий в истории", icon: "play.rectangle", tint: Theme.secondaryAccent)
            }.buttonStyle(.plain)
            if env.settings.foldersEnabled {
                Button(action: openCollections) {
                    ProfileMetric(value: env.collections.collections.count, title: "Коллекции", icon: "square.stack", tint: Theme.accent)
                }.buttonStyle(.plain)
            }
            if !env.settings.foldersEnabled {
                NavigationLink(value: LibrarySection.all) {
                    ProfileMetric(value: library.snapshot.visibleEntries.count, title: "В библиотеке",
                                  icon: "books.vertical", tint: Theme.accent)
                }.buttonStyle(.plain)
            }
            if let user = session.user {
                NavigationLink { FriendsView(store: social, userID: user.id) } label: {
                    ProfileMetric(value: social.friendships.filter { $0.status == "accepted" }.count,
                                  title: "Друзья", icon: "person.2", tint: Theme.secondaryAccent,
                                  isLoading: social.isLoading || social.errorMessage != nil)
                }.buttonStyle(.plain)
            } else {
                NavigationLink(value: LibrarySection.list(.completed)) {
                    ProfileMetric(value: library.snapshot.statusCounts[.completed, default: 0],
                                  title: "Просмотрено", icon: "checkmark.circle", tint: Theme.success)
                }.buttonStyle(.plain)
            }
        }
    }

    private enum ProfileListFilter: Hashable, CaseIterable, Identifiable {
        case all
        case status(LibraryStatus)

        static var allCases: [ProfileListFilter] {
            [.all, .status(.watching), .status(.completed), .status(.planned), .status(.onHold), .status(.dropped)]
        }

        var id: String {
            switch self {
            case .all: return "all"
            case .status(let s): return s.rawValue
            }
        }

        var title: String {
            switch self {
            case .all: return "Все"
            case .status(let s): return s.localizedName
            }
        }

        var section: LibrarySection {
            switch self {
            case .all: return .all
            case .status(let s): return .list(s)
            }
        }

        var emptyIcon: String {
            switch self {
            case .all: return "books.vertical"
            case .status(let s): return s.systemImage
            }
        }

        var emptyText: String {
            switch self {
            case .all: return "Список пуст. Добавляйте тайтлы со страницы аниме."
            case .status(.watching): return "В категории «Смотрю» пока нет тайтлов."
            case .status(.completed): return "В категории «Просмотрено» пока нет тайтлов."
            case .status(.planned): return "В категории «В планах» пока нет тайтлов."
            case .status(.onHold): return "В категории «Отложено» пока нет тайтлов."
            case .status(.dropped): return "В категории «Брошено» пока нет тайтлов."
            }
        }
    }

    private var profileListsSection: some View {
        let counts = library.snapshot.statusCounts
        let allEntries = library.snapshot.allListEntries
        let filtered: [LibraryEntry] = switch selectedListFilter {
        case .all: allEntries
        case .status(let status): library.snapshot.entries(in: status)
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Мои списки").font(.title3.bold())
                Spacer()
                NavigationLink(value: selectedListFilter.section) {
                    Text("Открыть").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(ProfileListFilter.allCases) { filter in
                        let count: Int = switch filter {
                        case .all: allEntries.count
                        case .status(let s): counts[s, default: 0]
                        }
                        let isSelected = selectedListFilter == filter
                        Button {
                            selectedListFilter = filter
                        } label: {
                            SelectionPill(title: filter.title, count: count, selected: isSelected)
                        }
                        .buttonStyle(PosterPressStyle())
                    }
                }
            }
            if filtered.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: selectedListFilter.emptyIcon)
                        .font(.title3)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28)
                    Text(selectedListFilter.emptyText)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(filtered.prefix(6)) { entry in
                        NavigationLink(value: entry.anime) {
                            HStack(spacing: 12) {
                                PosterImage(url: entry.anime.coverURL, cornerRadius: 8)
                                    .frame(width: 42, height: 63)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.anime.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .truncationMode(.tail)
                                    HStack(spacing: 6) {
                                        if let status = entry.status {
                                            Text(status.localizedName)
                                        } else if entry.isFavorite {
                                            Text("Избранное")
                                        }
                                        if let last = entry.lastEpisode, last > 0 {
                                            Text("· Серия \(last)")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if entry.id != filtered.prefix(6).last?.id {
                            Divider()
                        }
                    }
                    if filtered.count > 6 {
                        NavigationLink(value: selectedListFilter.section) {
                            HStack {
                                Text("Показать все (\(filtered.count))")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(Theme.accent)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .profilePanel()
    }

    private var libraryStats: some View {
        let counts = library.snapshot.statusCounts
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Статистика").font(.title3.bold())
                Spacer()
                NavigationLink(value: LibrarySection.all) {
                    Text("Все списки").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            if counts.values.reduce(0, +) == 0 {
                Text("Ваша история начинается здесь. Добавьте первый тайтл в библиотеку.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            ForEach(LibraryStatus.allCases, id: \.self) { status in
                NavigationLink(value: LibrarySection.list(status)) {
                    HStack(spacing: 12) {
                        Image(systemName: status.systemImage).font(.title3)
                            .foregroundStyle(statusColor(status)).frame(width: 28)
                        Text(status.localizedName).foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 8)
                        Text((counts[status] ?? 0).formatted()).font(.headline).monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let error = library.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger)
            }
        }.profilePanel()
    }

    private func statusColor(_ status: LibraryStatus) -> Color {
        switch status {
        case .watching: return Theme.success
        case .completed: return Theme.secondaryAccent
        case .planned: return Theme.accent
        case .onHold: return Theme.textSecondary
        case .dropped: return Theme.danger
        }
    }

    private var localMode: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("На этом устройстве", systemImage: "iphone").font(.headline)
            Text("Библиотека, история и прогресс сохраняются локально. Вход и синхронизация появятся после настройки Supabase.")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
        }.profilePanel()
    }

    private var accountDetails: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Синхронизация", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                Spacer()
                if session.isSyncing { ProgressView() }
            }
            if let date = session.lastSync {
                Text("Библиотека обновлена " + date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            if let message = session.lastSyncMessage {
                Text(message).font(.subheadline).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
            }
            if env.settings.foldersEnabled, let error = env.collections.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
            }
            if env.settings.foldersEnabled, let message = env.collections.importMessage {
                Text(message).font(.subheadline).foregroundStyle(Theme.success)
            }
            if env.settings.foldersEnabled {
                Button("Скопировать локальные папки в аккаунт") { confirmImportFolders = true }.frame(minHeight: 44)
                Text("Папки аккаунта синхронизируются вместе с библиотекой. Локальные папки можно перенести отдельно — оригинал останется на устройстве.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            Button("Синхронизировать сейчас") { Task { await session.syncIfNeeded(reason: .manual) } }
                .frame(minHeight: 44).disabled(session.isSyncing)
            Divider()
            DisclosureGroup("Данные аккаунта · только вам") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(session.user?.email ?? "Почта не указана").textSelection(.enabled)
                    if let profile = currentProfile {
                        Text("ID: " + profile.userID).textSelection(.enabled)
                        Text("Регистрация: " + String(profile.createdAt.prefix(10)))
                    }
                    Button("Выйти из аккаунта", role: .destructive) { confirmSignOut = true }.frame(minHeight: 44)
                }.font(.subheadline).padding(.top, 12)
            }.font(.subheadline)
        }.profilePanel()
    }
}

struct ProfileIdentityView: View {
    let profile: UserProfile?
    var fallbackName = "Мой профиль"
    var fallbackSubtitle = "Ваша личная история аниме"
    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let profile {
                    CosmeticProfileIdentity(profile: profile)
                } else {
                    AnivibeMark().frame(width: 84, height: 84).accessibilityHidden(true)
                }
            }
            Text(profile?.displayName ?? fallbackName)
                .font(.system(.title, design: .rounded, weight: .bold)).multilineTextAlignment(.center).textSelection(.enabled)
            if let username = profile?.username {
                Text("@" + username).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            Text(profile.flatMap { $0.bio.isEmpty ? nil : $0.bio } ?? fallbackSubtitle)
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let profile {
                Text("ID: " + profile.userID).font(.caption2.monospaced()).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                Label(profile.visibility.title,
                      systemImage: profile.visibility == .publicProfile ? "globe" : "lock")
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.surfaceElevated, in: Capsule())
            }
        }.frame(maxWidth: .infinity)
    }
}

private struct ProfileMetric: View {
    let value: Int
    let title: String
    let icon: String
    let tint: Color
    var isLoading = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.body.bold()).foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(isLoading ? "—" : value.formatted())
                    .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(title).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }.frame(maxWidth: .infinity, alignment: .leading).profilePanel()
            .accessibilityElement(children: .combine)
    }
}

struct AuthFormView: View {
    enum Mode: String, CaseIterable { case signIn = "Вход", signUp = "Регистрация", recover = "Восстановление" }

    @Environment(SessionStore.self) private var session
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var confirmationCode = ""
    @State private var resendAfter = Date.distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Picker("Режим", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            TextField("Электронная почта", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))

            if mode != .recover {
                SecureField(mode == .signUp ? "Пароль (от 8 символов)" : "Пароль", text: $password)
                    .textContentType(mode == .signUp ? .newPassword : .password)
                    .padding(10)
                    .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
            }

            if let pending = session.pendingConfirmationEmail {
                Text("Подтверждение: \(pending)").font(.footnote)
                TextField("Код из письма (6 цифр)", text: $confirmationCode)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                Button("Подтвердить код") { Task { await session.verifySignupCode(code: confirmationCode); confirmationCode = "" } }
                    .disabled(session.isBusy || confirmationCode.count != 6)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Button(context.date < resendAfter ? "Повторить через \(max(1, Int(resendAfter.timeIntervalSince(context.date)))) с" : "Отправить код повторно") {
                        resendAfter = Date().addingTimeInterval(60)
                        Task { await session.resendSignupCode() }
                    }.disabled(session.isBusy || context.date < resendAfter)
                }
            }
            Button("Войти через Google") { Task { await session.signInGoogle() } }.disabled(session.isBusy)

            if let error = session.errorMessage {
                Text(error).font(.footnote).foregroundStyle(Theme.danger)
            }
            if let info = session.infoMessage {
                Text(info).font(.footnote).foregroundStyle(Theme.success)
            }

            Button {
                Task {
                    switch mode {
                    case .signIn: await session.signIn(email: email, password: password)
                    case .signUp: await session.signUp(email: email, password: password)
                    case .recover: await session.recover(email: email)
                    }
                    password = ""
                }
            } label: {
                HStack {
                    Spacer()
                    if session.isBusy { ProgressView() } else { Text(buttonTitle).fontWeight(.semibold) }
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
            .disabled(session.isBusy || email.isEmpty || (mode != .recover && password.isEmpty))
        }
        .padding(.vertical, Theme.Spacing.s)
    }

    private var buttonTitle: String {
        switch mode {
        case .signIn: return "Войти"
        case .signUp: return "Создать аккаунт"
        case .recover: return "Отправить письмо"
        }
    }
}
