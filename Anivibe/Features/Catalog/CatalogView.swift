import SwiftUI
import AnivibeCore

struct CatalogView: View {
    /// ID тайтла для перехода из deep link (виджет). Каталог открывает его и сбрасывает.
    var openAnimeID: Binding<Int?> = .constant(nil)
    var requestedAction: Binding<CatalogAction?> = .constant(nil)
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var posterTransition
    @State private var model = CatalogViewModel()
    @State private var showFilters = false
    @State private var isSearchPresented = false
    @State private var path = NavigationPath()
    @State private var randomPick: Anime?
    @State private var opensRandomPick = false
    @State private var selectedRandomPick: Anime?
    @State private var scrollAnchor = UUID()
    @State private var showBackToTop = false

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: Theme.Spacing.m, alignment: .top)]
    /// Имя координатного пространства списка — для отслеживания прокрутки (iOS 17).
    private let scrollSpace = "catalog.scroll"

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            content
                .animation(AppMotion.fade(reduceMotion: reduceMotion), value: model.phase)
                .screenBackground()
                .navigationTitle("Каталог")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: Anime.self) { AnimeDetailsView(anime: $0) }
                .navigationDestination(for: CatalogPosterRoute.self) { posterDetails($0.anime) }
                .navigationDestination(for: DeepLinkedAnime.self) { AnimeDetailsView(snapshot: AnimeSnapshot(id: $0.id, title: "Загрузка…")) }
                .searchable(text: $model.query.search, isPresented: $isSearchPresented,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "Название аниме")
                .onChange(of: model.query.search) { _, _ in
                    model.handleSearchTextChange(catalog: env.catalog)
                }
                .onSubmit(of: .search, submitSearch)
                .searchSuggestions {
                    if !model.query.trimmedSearch.isEmpty {
                        suggestionsContent
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showFilters = true } label: {
                            Image(systemName: model.query.hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("Фильтры и сортировка")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            guard let anime = model.randomTitle() else { return }
                            randomPick = anime
                            opensRandomPick = true
                        } label: {
                            Image(systemName: "shuffle")
                        }
                        .disabled(!model.canPickRandomTitle)
                        .accessibilityLabel("Случайный тайтл")
                    }
                }
                .sheet(isPresented: $opensRandomPick, onDismiss: finishRandomPick) {
                    randomPickSheet
                }
                .sheet(isPresented: $showFilters) {
                    FilterSheet(query: $model.query, genres: model.genres,
                                genresUnavailable: model.genresUnavailable,
                                retryGenres: { await model.loadGenres(catalog: env.catalog) }) {
                        model.reload(catalog: env.catalog)
                    }
                    .presentationDetents([.medium, .large])
                }
                .task {
                    if model.phase == .idle || model.needsReload { model.reload(catalog: env.catalog) }
                }
                .task {
                    await model.loadGenres(catalog: env.catalog)
                }
                .task {
                    await model.loadCachedAnime(cache: env.cache)
                }
        }
        .onChange(of: openAnimeID.wrappedValue, initial: true) { _, _ in
            openDeepLinkedAnime()
        }
        .onChange(of: requestedAction.wrappedValue, initial: true) { _, action in
            guard let action else { return }
            path = NavigationPath()
            isSearchPresented = action == .search
            requestedAction.wrappedValue = nil
        }
        .onDisappear { model.cancelRequests() }
    }

    @ViewBuilder private var randomPickSheet: some View {
        if let anime = randomPick {
            RandomPickSheet(anime: anime, canReroll: model.canPickAnotherTitle(after: anime.id), reroll: {
                if let next = model.randomTitle(excluding: anime.id) {
                    randomPick = next
                }
            }, open: {
                selectedRandomPick = anime
                opensRandomPick = false
            })
            .presentationDetents([.medium, .large])
        }
    }

    private func finishRandomPick() {
        if let selectedRandomPick { path.append(selectedRandomPick) }
        selectedRandomPick = nil
        randomPick = nil
    }

    private func submitSearch() {
        guard !model.query.trimmedSearch.isEmpty else { return }
        isSearchPresented = false
        model.submitSearch(catalog: env.catalog)
    }

    /// Открывает тайтл из deep link, если он ожидает, и сбрасывает запрос.
    private func openDeepLinkedAnime() {
        guard let id = openAnimeID.wrappedValue else { return }
        // Виджет знает только ID. AnimeDetailsView(snapshot:) сам догрузит детали,
        // поэтому заголовок-заглушка виден лишь до окончания загрузки.
        isSearchPresented = false
        path = NavigationPath([DeepLinkedAnime(id: id)])
        openAnimeID.wrappedValue = nil
    }

    @ViewBuilder private var suggestionsContent: some View {
        if model.isSearchingLive && model.suggestions.isEmpty {
            HStack(spacing: Theme.Spacing.m) {
                ProgressView()
                    .controlSize(.small)
                Text("Ищем «\(model.query.trimmedSearch)»…")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 4)
        } else if model.suggestions.isEmpty, case .failed(let message) = model.phase {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .padding(.vertical, 4)
        } else if model.suggestions.isEmpty {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.textSecondary)
                Text("Ничего не найдено по запросу «\(model.query.trimmedSearch)»")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 4)
        } else {
            if model.isSearchingLive {
                HStack(spacing: Theme.Spacing.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Обновляем варианты…")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 2)
            }

            ForEach(model.suggestions.prefix(8)) { anime in
                NavigationLink(value: anime) {
                    SuggestionRow(anime: anime)
                }
                .buttonStyle(PosterPressStyle())
                .searchCompletion(anime.title.preferred)
            }

            Button(action: submitSearch) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.accent)
                    Text("Все результаты в каталоге («\(model.query.trimmedSearch)»)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle, .loading:
            if model.items.isEmpty {
                // Скелетон вместо спиннера: повторяет сетку постеров, поэтому
                // выдача «проявляется» на месте, без скачка раскладки.
                ScrollView {
                    filterSummary
                    PosterGridSkeleton(columns: columns, count: 12)
                }
                .scrollDisabled(true)
            } else {
                grid
            }
        case .empty:
            ScrollView {
                filterSummary
                EmptyStateView(systemImage: "magnifyingglass", title: "Ничего не найдено",
                               message: "Попробуйте другое название или ослабьте фильтры.",
                               actionTitle: model.query.hasActiveFilters ? "Сбросить фильтры" : nil) {
                    model.resetFilters()
                    model.reload(catalog: env.catalog)
                }
            }
        case .failed(let message):
            VStack(spacing: 0) {
                filterSummary
                ErrorStateView(message: message) { model.reload(catalog: env.catalog) }
            }
        case .loaded:
            grid
        }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Якорь начала списка: к нему возвращает кнопка «наверх», и по его
                // видимости решается, показывать ли кнопку (iOS 17, без scroll APIs 18).
                Color.clear
                    .frame(height: 0)
                    .id(scrollAnchor)
                    .background {
                        GeometryReader { geo in
                            Color.clear
                                .onChange(of: geo.frame(in: .named(scrollSpace)).minY, initial: true) { _, minY in
                                    let shouldShow = minY < -240
                                    guard showBackToTop != shouldShow else { return }
                                    withAnimation(AppMotion.fade(reduceMotion: reduceMotion)) {
                                        showBackToTop = shouldShow
                                    }
                                }
                        }
                    }
                filterSummary
                LazyVGrid(columns: columns, spacing: Theme.Spacing.l) {
                    ForEach(model.items) { anime in
                        posterLink(anime)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.s)
                paginationFooter
            }
            .coordinateSpace(name: scrollSpace)
            .onChange(of: model.loadedQuery) { previous, current in
                if previous != nil && previous != current {
                    proxy.scrollTo(scrollAnchor, anchor: .top)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable {
                model.reload(catalog: env.catalog)
                await model.awaitReload()
            }
            .overlay(alignment: .bottomTrailing) {
                if showBackToTop {
                    BackToTopButton {
                        withAnimation(AppMotion.panel(reduceMotion: reduceMotion)) {
                            proxy.scrollTo(scrollAnchor, anchor: .top)
                        }
                    }
                    .padding(Theme.Spacing.l)
                    .transition(AppMotion.panelTransition(reduceMotion: reduceMotion))
                }
            }
        }
    }

    @ViewBuilder private var paginationFooter: some View {
        if model.isLoadingMore {
            ProgressView()
                .accessibilityLabel("Загрузка следующей страницы")
                .padding()
        } else if model.hasNextPage {
            VStack(spacing: Theme.Spacing.s) {
                if model.pageLoadFailed {
                    Text("Не удалось загрузить следующую страницу")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                Button(model.pageLoadFailed ? "Повторить" : "Загрузить ещё") {
                    model.loadMore(catalog: env.catalog)
                }
                .buttonStyle(.bordered)
            }
            .padding(Theme.Spacing.l)
        }
    }

    private func posterLink(_ anime: Anime) -> some View {
        NavigationLink(value: CatalogPosterRoute(anime: anime)) {
            let card = PosterCard(anime: anime)
            if #available(iOS 18.0, *), !reduceMotion {
                card.matchedTransitionSource(id: anime.id, in: posterTransition)
            } else {
                card
            }
        }
        .buttonStyle(PosterPressStyle())
        .folderMenu(anime.snapshot, preview: true)
        .onAppear { model.loadMoreIfNeeded(current: anime, catalog: env.catalog) }
    }

    @ViewBuilder private func posterDetails(_ anime: Anime) -> some View {
        let details = AnimeDetailsView(anime: anime)
        if #available(iOS 18.0, *), !reduceMotion {
            details.navigationTransition(.zoom(sourceID: anime.id, in: posterTransition))
        } else {
            details
        }
    }

    private var filterSummary: some View {
        VStack(spacing: 0) {
            CatalogSortBar(query: model.query) { sort in
                model.query.sort = sort
                model.reload(catalog: env.catalog)
            }
            if model.query.hasActiveFilters {
                ActiveFiltersSummary(query: model.query) { updatedQuery in
                    withAnimation(AppMotion.selection(reduceMotion: reduceMotion)) {
                        model.query = updatedQuery
                    }
                    model.reload(catalog: env.catalog)
                }
                .padding(.horizontal, Theme.Spacing.l)
                .transition(.opacity)
            }
        }
    }
}

private struct CatalogPosterRoute: Hashable {
    let anime: Anime
}

private struct SuggestionRow: View {
    let anime: Anime

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            PosterImage(url: anime.coverURL, placeholderColorHex: anime.coverColorHex, cornerRadius: 6)
                .frame(width: 40, height: 40 / Theme.posterAspect)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        // Токен темы, а не белая линия: на светлом фоне она пропадала.
                        .strokeBorder(Theme.separator.opacity(0.7), lineWidth: 0.5)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(anime.title.preferred)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                if let secondary = secondaryTitle, secondary != anime.title.preferred {
                    Text(secondary)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    if let score = anime.averageScore {
                        Text(Anime.scoreText(score))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    let meta = anime.metaLine
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .folderMenu(anime.snapshot)
    }

    private var secondaryTitle: String? {
        if anime.title.russian != nil {
            return anime.title.romaji ?? anime.title.english
        } else {
            return anime.title.english ?? anime.title.romaji
        }
    }
}

private struct ActiveFiltersSummary: View {
    let query: CatalogQuery
    let apply: (CatalogQuery) -> Void

    var body: some View {
        FlowLayout {
            ForEach(query.genres.sorted(), id: \.self) { genre in
                filterChip(CatalogLocalization.genre(genre)) { $0.genres.remove(genre) }
            }
            if let yearsLabel {
                filterChip(yearsLabel) { $0.year = nil }
            }
            if let status = query.status {
                filterChip(status.localizedName) { $0.status = nil }
            }
            if let season = query.season {
                filterChip(season.localizedName) { $0.season = nil }
            }
            ForEach(query.formats.sorted { $0.rawValue < $1.rawValue }, id: \.self) { format in
                filterChip(format.localizedName) { $0.formats.remove(format) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var yearsLabel: String? {
        if let year = query.year { return String(year) }
        if let from = query.yearFrom, let to = query.yearTo { return "\(from)–\(to)" }
        if let from = query.yearFrom { return "от \(from)" }
        if let to = query.yearTo { return "до \(to)" }
        return nil
    }

    private func filterChip(_ title: String, remove: @escaping (inout CatalogQuery) -> Void) -> some View {
        Button {
            var updatedQuery = query
            remove(&updatedQuery)
            apply(updatedQuery)
        } label: {
            Chip(text: title, systemImage: "xmark", tint: Theme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PosterPressStyle())
        .accessibilityLabel("Убрать фильтр «\(title)»")
    }
}

/// Маршрут deep link из виджета: известен только ID тайтла.
/// `AnimeDetailsView(snapshot:)` догружает детали по этому ID.
struct DeepLinkedAnime: Hashable {
    let id: Int
}
