import SwiftUI
import AnivibeCore

/// Круглая кнопка возврата к началу списка.
struct BackToTopButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 44, height: 44)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .accessibilityLabel("Наверх")
        .buttonStyle(PosterPressStyle())
    }
}

/// Шит рандомайзера: «мне нечего смотреть» — карточка случайного тайтла.
struct RandomPickSheet: View {
    let anime: Anime
    let canReroll: Bool
    let reroll: () -> Void
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            Text("Может, это?")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)

            ScrollView {
                ZStack(alignment: .topLeading) {
                    recommendation
                        .id(anime.id)
                        .transition(.opacity)
                }
                .animation(AppMotion.fade(reduceMotion: reduceMotion), value: anime.id)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.m) { actions }
                VStack(spacing: Theme.Spacing.s) { actions }
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxHeight: .infinity, alignment: .top)
        .screenBackground()
    }

    private var recommendation: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.l) {
            PosterImage(url: anime.coverURL, placeholderColorHex: anime.coverColorHex)
                .aspectRatio(Theme.posterAspect, contentMode: .fit)
                .frame(width: 110)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(anime.title.preferred)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                if let score = anime.averageScore {
                    Text(Anime.scoreText(score))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                let meta = anime.metaLine
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Ещё раз", action: reroll)
            .buttonStyle(.bordered)
            .disabled(!canReroll)
        Button("К тайтлу", action: open)
            .buttonStyle(.borderedProminent)
    }
}

/// Keep the sort control visible in empty and error states as well as over results.
struct CatalogSortBar: View {
    let query: CatalogQuery
    let select: (CatalogSort) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var options: [CatalogSort] {
        CatalogSort.userSelectable.filter { $0 != .relevance || !query.trimmedSearch.isEmpty }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { sort in
                        let selected = query.effectiveSort == sort
                        Button {
                            if !selected { select(sort) }
                        } label: {
                            SelectionPill(title: title(for: sort), icon: icon(for: sort), selected: selected)
                        }
                        .buttonStyle(PosterPressStyle())
                        .accessibilityLabel(sort.localizedName)
                        .id(sort)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
            }
            .onChange(of: query.effectiveSort, initial: true) { old, current in
                withAnimation(AppMotion.selection(reduceMotion: reduceMotion || old == current)) {
                    proxy.scrollTo(current, anchor: .center)
                }
            }
        }
    }

    private func title(for sort: CatalogSort) -> String {
        switch sort {
        case .popularity: return "Популярное"
        case .score: return "Рейтинг"
        case .newest: return "Новинки"
        case .relevance: return "Совпадения"
        default: return sort.localizedName
        }
    }

    private func icon(for sort: CatalogSort) -> String {
        switch sort {
        case .relevance: return "magnifyingglass"
        case .popularity: return "heart.fill"
        case .trending: return "flame.fill"
        case .score: return "star.fill"
        case .title: return "textformat"
        case .newest, .recentlyAdded: return "calendar"
        }
    }
}
