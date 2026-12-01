import SwiftUI

/// StandBy: a calm, full-screen clock with the date, weather and what's playing, shown after you've
/// been away (like StandBy on iPhone). Moving the mouse or pressing a key brings your desktop back.
struct StandByView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var weather: WeatherService

    init(model: IslandModel) {
        self.model = model
        media = model.media
        weather = model.weather
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            // Drift slowly to avoid burn-in.
            let minute = Calendar.current.component(.minute, from: context.date)
            let drift = CGSize(width: CGFloat((minute % 6) - 3) * 8, height: CGFloat((minute % 4) - 2) * 6)
            ZStack {
                Color.black
                HStack(alignment: .center, spacing: 60) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 150, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(
                                LinearGradient(colors: [model.accent, model.accent.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                            )
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: 28, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                        if let now = weather.current {
                            HStack(spacing: 10) {
                                Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                                    .symbolRenderingMode(.multicolor)
                                Text("\(weather.formatted(now.temperature)) · \(WeatherService.describe(code: now.code))")
                            }
                            .font(.system(size: 24, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.top, 8)
                        }
                    }
                    if let track = media.current {
                        VStack(alignment: .leading, spacing: 10) {
                            ArtworkView(image: media.artwork, cornerRadius: 24, accent: model.accent)
                                .frame(width: 220, height: 220)
                                .shadow(color: model.accent.opacity(0.4), radius: 30)
                            Text(track.title)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.system(size: 18, weight: .medium, design: .rounded))
                                .foregroundStyle(model.accent)
                                .lineLimit(1)
                        }
                        .frame(width: 240)
                        .foregroundStyle(.white)
                    }
                }
                .offset(drift)
                .animation(.easeInOut(duration: 2), value: minute)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}
