import KeyboardKit
import SwiftUI

/// One finger sliding over the letters: where it started, the path so far
/// (in the keyboard's coordinate space) and whether it has moved far enough
/// to be a swipe rather than a tap that slid.
struct SwipeSession {
    let action: KeyboardAction
    /// Top-left of the key the finger went down on: KeyboardKit reports drags
    /// relative to that key.
    let origin: CGPoint
    var points: [CGPoint]
    var isActive = false

    /// A tap slides a few points; leaving half a key behind is a swipe.
    static func threshold(keyWidth: CGFloat) -> CGFloat { keyWidth * 0.55 }

    var length: CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}

/// The trail drawn under the finger while it swipes. Main thread only, like
/// the action handler that feeds it.
final class SwipeTrail: ObservableObject {
    @Published private(set) var points: [CGPoint] = []
    @Published private(set) var isVisible = false

    /// Only the recent stretch is drawn, like a comet's tail: this many
    /// points of path, however densely the touches arrive.
    private static let tailLength: CGFloat = 150
    private var length: CGFloat = 0

    func begin(_ points: [CGPoint]) {
        self.points = []
        length = 0
        points.forEach(extend)
        isVisible = true
    }

    func extend(to point: CGPoint) {
        if let last = points.last { length += hypot(point.x - last.x, point.y - last.y) }
        points.append(point)
        while points.count > 2, length > Self.tailLength {
            length -= hypot(points[1].x - points[0].x, points[1].y - points[0].y)
            points.removeFirst()
        }
    }

    func end() {
        isVisible = false
    }
}

struct SwipeTrailView: View {
    @ObservedObject var trail: SwipeTrail

    var body: some View {
        Canvas { context, _ in
            let points = trail.points
            guard points.count > 1 else { return }
            // Thin and faint at the tail, full under the finger.
            for index in 1..<points.count {
                let progress = Double(index) / Double(points.count - 1)
                var segment = Path()
                segment.move(to: points[index - 1])
                segment.addLine(to: points[index])
                context.stroke(segment, with: .color(Brand.blue.opacity(0.15 + 0.55 * progress)),
                               style: StrokeStyle(lineWidth: 3 + 5 * progress, lineCap: .round))
            }
        }
        .opacity(trail.isVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: trail.isVisible)
        .allowsHitTesting(false)
    }
}

/// Where each letter key was laid out, by lowercase letter, in the
/// keyboard's coordinate space. Swipe typing needs the real frames: a path
/// is only meaningful against the keys it crossed.
struct KeyFramesKey: PreferenceKey {
    static let space = "controlv.keyboard"
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this key's frame when it is a letter key.
    @ViewBuilder
    func reportsKeyFrame(for action: KeyboardAction) -> some View {
        if case .character(let character) = action, character.count == 1, character.first?.isLetter == true {
            background(GeometryReader { geometry in
                Color.clear.preference(key: KeyFramesKey.self, value: [character.lowercased(): geometry.frame(in: .named(KeyFramesKey.space))])
            })
        } else {
            self
        }
    }
}
