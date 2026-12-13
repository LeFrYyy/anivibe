import SwiftUI
import AnivibeCore

/// Карточка тайтла: постер 2:3, название, краткая мета-строка, опциональный прогресс.
struct PosterCard: View {
    let title: String
    let coverURL: URL?
    var colorHex: String?
    var subtitle: String?
    var progress: Double?
    var badge: String?
    var score: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PosterImage(url: coverURL, placeholderColorHex: colorHex)
                .aspectRatio(Theme.posterAspect, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(Theme.textPrimary.opacity(0.10), lineWidth: 0.75)
                }
                .overlay(alignment: .topLeading) {
                    if let badge {
                        Text(badge)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .foregroundStyle(.white)
                            .background(Color.black.opacity(0.78), in: Capsule())
                            .padding(7)
                    } else if let score {
                        ScoreBadge(score: score).padding(7)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let progress {
                        ProgressBar(value: progress)
                            .frame(height: 4)
                            .padding(.horizontal, 6)
                            .padding(.bottom, 6)
                    }
                }
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension PosterCard {
    init(anime: Anime, progress: Double? = nil) {
        self.init(title: anime.title.preferred, coverURL: anime.coverURL, colorHex: anime.coverColorHex,
                  subtitle: anime.metaLine, progress: progress,
                  score: anime.averageScore)
    }
}

extension Anime {
    /// Оценка AniList 0–100 → «★ 8.5».
    static func scoreText(_ score: Int) -> String {
        "★ " + String(format: "%.1f", Double(score) / 10)
    }

    /// «2019 · ТВ · 26 эп.» (для онгоинга — «2026 · ТВ · 2/? эп.») — только известные значения.
    var metaLine: String {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let format { parts.append(format.localizedName) }
        if let aired = airedEpisodesText {
            parts.append("\(aired) эп.")          // онгоинг: «2/11 эп.» или «2/? эп.»
        } else if let episodeCount {
            parts.append("\(episodeCount) эп.")
        } else if status == .releasing {
            parts.append("онгоинг")
        }
        return parts.joined(separator: " · ")
    }
}

struct ScoreBadge: View {
    let score: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.yellow)
            Text(String(format: "%.1f", Double(score) / 10)).monospacedDigit()
        }
        .font(.caption.bold())
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.black.opacity(0.76), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Рейтинг \(Double(score) / 10, specifier: "%.1f") из 10")
    }
}

struct ProgressBar: View {
    let value: Double
    private var safeValue: Double { value.isFinite ? min(1, max(0, value)) : 0 }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.textSecondary.opacity(0.25))
                Capsule().fill(Theme.accent)
                    .frame(width: geo.size.width * safeValue)
            }
        }
        .accessibilityLabel("Просмотрено \(Int(safeValue * 100))%")
    }
}

/// Quiet visual press feedback; no vibration for routine navigation.
struct PosterPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(AppMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
