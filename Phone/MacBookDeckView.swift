import SwiftUI

struct MacBookDeckView: View {
    let send: (InputAction) -> Void
    let openSettings: () -> Void
    let generation: Int
    let supportsNavigation: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let keyboardWidth = width * 0.894
            let keyboardHeight = height * 0.52
            let inset = min(width * 0.0085, height * 0.012)
            let well = RoundedRectangle(cornerRadius: inset * 1.5, style: .continuous)
            let pad = RoundedRectangle(cornerRadius: min(width, height) * 0.023, style: .continuous)

            ZStack {
                LinearGradient(stops: [
                    .init(color: Color(white: 0.64), location: 0),
                    .init(color: Color(white: 0.75), location: 0.19),
                    .init(color: Color(white: 0.84), location: 0.65),
                    .init(color: Color(white: 0.90), location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

                Capsule().fill(Color(white: 0.105))
                    .frame(width: width * 0.69, height: max(1, height * 0.014))
                    .position(x: width * 0.5, y: height * 0.007)
                    .accessibilityHidden(true)

                ForEach([0.027, 0.973], id: \.self) { x in
                    SpeakerGrille()
                        .frame(width: width * 0.043, height: height * 0.482)
                        .position(x: width * x, y: height * 0.333)
                }

                KeyboardDeck(mode: .macBook, send: send, openSettings: openSettings)
                    .padding(inset)
                    .frame(width: keyboardWidth, height: keyboardHeight)
                    .background(well.fill(Color(white: 0.065)))
                    .overlay(well.strokeBorder(.black.opacity(0.9), lineWidth: 0.85).allowsHitTesting(false))
                    .shadow(color: .white.opacity(0.45), radius: 0.4, y: 0.8)
                    .position(x: width / 2, y: height * 0.333)
                    .id(generation)

                Trackpad(send: send, supportsNavigation: supportsNavigation)
                    .background(pad.fill(.black.opacity(0.015)))
                    .overlay(pad.strokeBorder(.black.opacity(0.22), lineWidth: 0.7).allowsHitTesting(false))
                    .frame(width: width * 0.417, height: height * 0.368)
                    .position(x: width / 2, y: height * 0.790)
                    .id(generation)

                Capsule().fill(.black.opacity(0.085))
                    .frame(width: width * 0.17, height: max(1, height * 0.005))
                    .position(x: width * 0.5, y: height * 0.9975)
                    .accessibilityHidden(true)
            }
            .frame(width: width, height: height)
        }
    }
}

private struct SpeakerGrille: View {
    var body: some View {
        Canvas { context, size in
            let pitch = max(1.15, size.width / 10.5)
            let diameter = pitch * 0.43
            var holes = Path()
            var row = 0
            var y = diameter / 2
            while y + diameter <= size.height {
                var x = row.isMultiple(of: 2) ? diameter / 2 : diameter / 2 + pitch / 2
                while x + diameter <= size.width {
                    holes.addEllipse(in: CGRect(x: x, y: y, width: diameter, height: diameter))
                    x += pitch
                }
                y += pitch * 0.86
                row += 1
            }
            context.fill(holes, with: .color(.black.opacity(0.45)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
