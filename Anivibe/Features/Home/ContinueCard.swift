import SwiftUI
import AnivibeCore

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
