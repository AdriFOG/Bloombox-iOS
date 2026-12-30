import SwiftUI

struct BloomSettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        Form {
            content().listRowBackground(Color.primary.opacity(0.065))
        }.modifier(BloomBoxSettingsBackground())
    }
}

struct BloomBoxSettingsBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity).scrollContentBackground(.hidden)
                .background(BloomBoxUpdateBackdrop().ignoresSafeArea())
                .toolbarBackground(.hidden, for: .navigationBar)
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity).background(BloomBoxUpdateBackdrop().ignoresSafeArea())
        }
    }
}

struct BloomBoxUpdateBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["leaf.fill", "arrow.down.circle", "gearshape", "sparkles", "shippingbox", "heart", "gamecontroller", "music.note"]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80)
                for index in 0..<24 {
                    let x = CGFloat((index * 137) % 100) / 100 * size.width
                    let position = (Double(index * 53 % 100) / 100 + time / 80).truncatingRemainder(dividingBy: 1)
                    let y = CGFloat(position) * size.height
                    context.draw(Text(Image(systemName: symbols[index % symbols.count])).font(.system(size: 20 + CGFloat(index % 4) * 7)).foregroundColor(.purple.opacity(0.12)), at: CGPoint(x: x, y: y))
                }
            }
        }.background(Color(uiColor: .systemBackground)).allowsHitTesting(false).accessibilityHidden(true)
    }
}
