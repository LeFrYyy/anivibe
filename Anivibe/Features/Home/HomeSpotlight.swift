import SwiftUI
import AnivibeCore

/// A manually paged selection from the same feed as the poster shelves.
struct HomeSpotlight: View {
    let feed: HomeFeed

    var body: some View {
        let inTrends = !feed.trending.isEmpty
        let picks = (inTrends ? feed.trending : feed.popular).prefix(5)
        if !picks.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(picks.enumerated()), id: \.element.id) { index, anime in
                        NavigationLink(value: anime) {
                            SpotlightCover(anime: anime, inTrends: inTrends, index: index, count: picks.count)
                        }
                        .buttonStyle(PosterPressStyle())
                        .folderMenu(anime.snapshot, preview: true)
                        .padding(.horizontal, Theme.Spacing.l)
                        .containerRelativeFrame(.horizontal)
                    }
                }
            }
            .scrollTargetBehavior(.paging)
        }
    }
}

private struct SpotlightCover: View {
    let anime: Anime
    let inTrends: Bool
    let index: Int
    let count: Int

    private var metadata: String {
        var parts = [String]()
        if let year = anime.year { parts.append(String(year)) }
        if let format = anime.format { parts.append(format.localizedName) }
        parts += anime.genres.prefix(2).map(CatalogLocalization.genre)
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(inTrends ? "В тренде" : "Популярное", systemImage: inTrends ? "flame.fill" : "sparkles")
                    .font(.caption.bold())
                    .padding(.vertical, 6).padding(.horizontal, 10)
                    .background(Color.black.opacity(0.65), in: Capsule())
                Spacer(minLength: 4)
                if let score = anime.averageScore { ScoreBadge(score: score) }
            }
            Spacer(minLength: 60)
            Text(anime.title.preferred)
                .font(.system(.title, design: .rounded, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.86)
                .multilineTextAlignment(.leading)
            if !metadata.isEmpty {
                Text(metadata)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }
            HStack(spacing: Theme.Spacing.s) {
                HStack(spacing: 8) {
                    Text("Подробнее")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .font(.subheadline.bold())
                .foregroundStyle(Color.black)
                .padding(.horizontal, 16).frame(minHeight: 40)
                .background(.white, in: Capsule())
                Spacer(minLength: 2)
                if count > 1 {
                    HStack(spacing: 5) {
                        ForEach(0..<count, id: \.self) { i in
                            Capsule().fill(.white.opacity(i == index ? 1 : 0.42))
                                .frame(width: i == index ? 17 : 5, height: 5)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 296, alignment: .leading)
        .background {
            let base = Color(red: 0.06, green: 0.06, blue: 0.12)
            ZStack(alignment: .top) {
                base
                // Keep more of the extra-wide AniList image visible above the title.
                PosterImage(url: anime.bannerURL ?? anime.coverURL, placeholderColorHex: anime.coverColorHex, cornerRadius: 0)
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.18), location: 0),
                            .init(color: .clear, location: 0.28),
                            .init(color: base.opacity(0.74), location: 0.75),
                            .init(color: base, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.bottom, 76)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(.white.opacity(0.13), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(index + 1) из \(count)")
    }
}

struct ContinueCard: View {
    let item: ContinueWatchingItem
    let subtitle: String

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            PosterImage(url: item.anime.coverURL, cornerRadius: 11)
                .frame(width: 62, height: 90)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.anime.title)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                if item.resume.isNextEpisode {
                    Label("Новая серия", systemImage: "sparkles")
                        .foregroundStyle(Theme.success).font(.caption.bold())
                } else if !item.resume.isFinishedSourceEpisode {
                    ProgressBar(value: item.resume.fraction).frame(height: 4).padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(Theme.textSecondary)
                .padding(.trailing, 6)
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5) }
        .accessibilityElement(children: .combine)
    }
}
