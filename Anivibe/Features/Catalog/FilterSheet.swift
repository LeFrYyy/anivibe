import SwiftUI
import AnivibeCore

struct FilterSheet: View {
    @Binding var query: CatalogQuery
    let genres: [String]
    let genresUnavailable: Bool
    let retryGenres: () async -> Void
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CatalogQuery()

    private var years: [Int] {
        let current = max(1960, Calendar.current.component(.year, from: Date()) + 1)
        return Array((1960...current).reversed())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Сортировка") {
                    Picker("Порядок", selection: Binding(
                        get: { draft.effectiveSort },
                        set: { draft.sort = $0 }
                    )) {
                        ForEach(CatalogSort.userSelectable.filter { $0 != .relevance || !draft.trimmedSearch.isEmpty }, id: \.self) {
                            Text($0.localizedName).tag($0)
                        }
                    }
                }
                Section("Статус и год") {
                    Picker("Статус", selection: $draft.status) {
                        Text("Любой").tag(AiringStatus?.none)
                        ForEach(AiringStatus.filterable, id: \.self) { Text($0.localizedName).tag(Optional($0)) }
                    }
                    Picker("Сезон", selection: $draft.season) {
                        Text("Любой").tag(AnimeSeason?.none)
                        ForEach(AnimeSeason.allCases, id: \.self) { Text($0.localizedName).tag(Optional($0)) }
                    }
                    Picker("Год от", selection: $draft.yearFrom) {
                        Text("Любой").tag(Int?.none)
                        ForEach(years, id: \.self) { Text(String($0)).tag(Optional($0)) }
                    }
                    Picker("Год до", selection: $draft.yearTo) {
                        Text("Любой").tag(Int?.none)
                        ForEach(years, id: \.self) { Text(String($0)).tag(Optional($0)) }
                    }
                }
                Section("Формат") {
                    ForEach([AnimeFormat.tv, .movie, .ona, .ova, .special, .tvShort], id: \.self) { f in
                        Toggle(f.localizedName, isOn: Binding(
                            get: { draft.formats.contains(f) },
                            set: { on in if on { draft.formats.insert(f) } else { draft.formats.remove(f) } }))
                    }
                }
                Section {
                    if genresUnavailable {
                        Button("Загрузить жанры ещё раз") { Task { await retryGenres() } }
                    } else if genres.isEmpty {
                        ProgressView("Загружаем жанры…")
                    }
                    FlowLayout(spacing: 6) {
                        ForEach(genres, id: \.self) { genre in
                            let active = draft.genres.contains(genre)
                            Button {
                                if active { draft.genres.remove(genre) }
                                else if draft.genres.count < CatalogQuery.maxGenres { draft.genres.insert(genre) }
                            } label: {
                                SelectionPill(title: CatalogLocalization.genre(genre), selected: active)
                            }
                            .buttonStyle(PosterPressStyle())
                            .disabled(!active && draft.genres.count >= CatalogQuery.maxGenres)
                        }
                    }
                } header: {
                    Text("Жанры")
                } footer: {
                    Text("Показывать аниме со всеми выбранными жанрами. Можно выбрать до \(CatalogQuery.maxGenres).")
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Сбросить") {
                        draft = CatalogQuery(search: query.search, sort: .relevance, perPage: draft.perPage)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        var updated = draft
                        updated.search = query.search
                        // Перевёрнутый диапазон доводим до корректного, иначе он молча ничего не найдёт.
                        if let from = updated.yearFrom, let to = updated.yearTo, from > to {
                            updated.yearFrom = to
                            updated.yearTo = from
                        }
                        query = updated
                        apply()
                        dismiss()
                    }
                }
            }
        }
        .onAppear { draft = query }
    }
}
