import Foundation
import SwiftUI

@main
struct OrbitHome: App {
    var body: some Scene {
        WindowGroup { Home() }
    }
}

private enum Palette {
    static let night = Color(red: 0.055, green: 0.067, blue: 0.15)
    static let cream = Color(red: 1, green: 0.98, blue: 0.91)
    static let gold = Color(red: 1, green: 0.84, blue: 0.48)
    static let mint = Color(red: 0.51, green: 0.96, blue: 0.91)
    static let silver = Color(red: 0.76, green: 0.81, blue: 0.9)
}

private struct Home: View {
    @State private var page: URL?

    var body: some View {
        ZStack {
            Palette.night
            if let page {
                GeometryReader { proxy in
                    let width = min(1180, proxy.size.width * (proxy.size.width < 650 ? 0.90 : 0.88))
                    ScrollView {
                        Landing(page: page, width: width)
                            .frame(width: width)
                            .frame(width: proxy.size.width)
                    }
                }
            }
        }
        .onOpenURL { page = $0 }
    }
}

private struct Landing: View {
    let page: URL
    let width: CGFloat
    private var compact: Bool { width < 810 }
    private var imageWidth: CGFloat { compact ? min(width, 600) : width * 0.565 }
    private let source = URL(string: "https://github.com/AttilaTheFun/orbit")!

    private func local(_ path: String) -> URL {
        URL(string: path, relativeTo: page)!.absoluteURL
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: width < 390 ? 16 : 26) {
                HStack(spacing: 9) {
                    AsyncImage(url: local("assets/planet.svg")) { $0.resizable() } placeholder: { Color.clear }
                        .frame(width: 38, height: 38)
                    Text("ORBIT").tracking(3).font(.system(size: 18, weight: .bold)).foregroundColor(Palette.cream)
                }
                Spacer(minLength: 0)
                destination("Credits", local("app/OrbitCredits.txt"))
                destination("Source", source)
            }.frame(height: compact ? 74 : 94)

            if compact {
                picture
                launch(width: min(width, 600)).padding(.vertical, 30)
            } else {
                HStack(spacing: 0) {
                    launch(width: width - imageWidth)
                    picture
                }.padding(.vertical, 42)
            }
            rule

            if compact {
                VStack(alignment: .leading, spacing: 22) {
                    notes(column: min(width, 600))
                }.padding(.vertical, 32)
            } else {
                HStack(alignment: .top, spacing: 40) {
                    notes(column: (width - 80) / 3)
                }.padding(.vertical, 42)
            }
            rule
            HStack {
                destination("Flight guide", source.appendingPathComponent("blob/main/README.md"))
                Spacer(minLength: 8)
                destination("License", local("app/LICENSE"))
            }.padding(.vertical, 24)
        }
    }

    private var rule: some View { Rectangle().fill(Palette.cream.opacity(0.17)).frame(height: 1) }

    private func destination(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(Palette.silver)
                .padding(.vertical, 10)
        }.buttonStyle(.plain)
    }

    private func launch(width: CGFloat) -> some View {
        let size = min(78, width * (compact ? 0.126 : 0.16))
        return VStack(alignment: .leading, spacing: 18) {
            Text(compact ? "The Lost Chord" : "The Lost\nChord")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .tracking(-size * 0.04).foregroundColor(Palette.cream)
                .accessibilityAddTraits(.isHeader).accessibilityHeading(.h1)
                .fixedSize(horizontal: false, vertical: true)
            Text("Leap between six tiny worlds. Ring their bells and bring the music back.")
                .font(.system(size: compact ? 18 : 20)).lineSpacing(5)
                .foregroundColor(Palette.silver).fixedSize(horizontal: false, vertical: true)
            Link(destination: local("app/")) {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                    Text("Play Orbit")
                }.font(.system(size: 18, weight: .bold)).foregroundColor(Palette.night)
                    .padding(.horizontal, 26).frame(height: 54)
                    .background(Capsule().fill(Palette.mint))
            }.buttonStyle(.plain)
            Text("Requires a browser with WebGPU")
                .font(.system(size: 14)).foregroundColor(Palette.silver)
        }.padding(.trailing, compact ? 0 : 36).frame(width: width, alignment: .leading)
    }

    private var picture: some View {
        AsyncImage(url: local("assets/orbit.webp")) { image in
            image.resizable().scaledToFill()
        } placeholder: { Color(red: 0.12, green: 0.15, blue: 0.27) }
        .frame(width: imageWidth, height: imageWidth * 0.59).clipped().cornerRadius(24)
        .accessibilityLabel("The pilot on the Meadow launch pad, waving toward the icy planet Frost.")
    }

    @ViewBuilder private func notes(column: CGFloat) -> some View {
        note("First flight", "At the edge of the Meadow, tap Jump or press Space. Let gravity carry you to Frost.", column)
        note("Race your echo", "Rewind a jump in Theater. Take another route and watch your last flight unfold beside you.", column)
        note("Remix gravity", "Open Edit while flying. Change a planet’s pull or try a new jump in Swift, then share the flight.", column)
    }

    private func note(_ title: String, _ text: String, _ column: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundColor(Palette.gold)
            Text(text).font(.system(size: 16)).lineSpacing(4).foregroundColor(Palette.silver)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(width: column, alignment: .leading)
    }
}
