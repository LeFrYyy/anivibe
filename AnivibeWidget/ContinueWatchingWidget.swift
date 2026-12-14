import WidgetKit
import SwiftUI
import UIKit
import AnivibeCore

/// Виджет «Продолжить просмотр». Тап открывает deep link `anivibe://anime/<id>`.
struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AnivibeContinueWatching", provider: ContinueWatchingProvider()) { entry in
            ContinueWatchingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Продолжить просмотр")
        .description("Последнее аниме из «Продолжить просмотр», номер серии и прогресс.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct ContinueWatchingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ContinueWatchingEntry

    var body: some View {
        if let item = entry.snapshot.primaryItem {
            layout(item)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(WidgetSnapshot.deepLink(for: item.id))
                .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: 6) {
                Image(systemName: entry.hasSharedContainer ? "play.circle" : "exclamationmark.triangle")
                    .font(.title2).foregroundStyle(WidgetTheme.accent).widgetAccentable()
                Text("Продолжить просмотр").font(.caption.bold())
                Text(entry.hasSharedContainer
                     ? "Начните смотреть аниме в Anivibe"
                     : "При подписи нужен общий App Group для Anivibe и виджета")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func layout(_ item: WidgetSnapshot.Item) -> some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 14) {
                poster.frame(width: 80)
                VStack(alignment: .leading, spacing: 6) {
                    heading
                    Spacer(minLength: 0)
                    details(item)
                }
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                heading
                poster
                details(item)
            }
        default:
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    poster.frame(width: 44, height: 44)
                    Spacer()
                    Image(systemName: "play.circle.fill")
                        .font(.title2).foregroundStyle(WidgetTheme.accent).widgetAccentable()
                }.accessibilityHidden(true)
                Spacer(minLength: 0)
                details(item)
            }
        }
    }

    private var heading: some View {
        Label("Продолжить", systemImage: "play.fill")
            .font(.caption.weight(.bold))
            .foregroundStyle(WidgetTheme.accent)
            .widgetAccentable()
    }

    private func details(_ item: WidgetSnapshot.Item) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.title)
                .font(family == .systemSmall ? .subheadline.bold() : .headline)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
            Text(item.subtitle)
                .font(.caption.monospacedDigit())
                .foregroundStyle(WidgetTheme.secondaryText)
                .lineLimit(1).minimumScaleFactor(0.75)
            if item.episodeState == nil {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(WidgetTheme.progressTrack)
                        Capsule().fill(WidgetTheme.accent)
                            .frame(width: geo.size.width * item.safeProgress)
                            .widgetAccentable()
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var poster: some View {
        Rectangle().fill(WidgetTheme.progressTrack)
            .overlay {
                if let data = entry.snapshot.posterJPEG, let image = UIImage(data: data) {
                    let artwork = Image(uiImage: image).resizable()
                    if #available(iOS 18.0, *) {
                        artwork.widgetAccentedRenderingMode(.desaturated).scaledToFill()
                    } else {
                        artwork.scaledToFill()
                    }
                } else {
                    Image(systemName: "film.stack").font(.title3).foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: family == .systemSmall ? 10 : 14, style: .continuous))
            .accessibilityHidden(true)
    }
}
