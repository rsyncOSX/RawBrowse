import SwiftUI

struct FocusPointBracketMarker: Shape {
    let normalizedX: CGFloat
    let normalizedY: CGFloat
    let boxSize: CGFloat
    let imageSize: CGSize

    nonisolated func path(in rect: CGRect) -> Path {
        let drawRect = fittedImageRect(imageSize: imageSize, containerSize: rect.size)
        let cx = drawRect.minX + normalizedX * drawRect.width
        let cy = drawRect.minY + normalizedY * drawRect.height
        let half = boxSize / 2
        let bracket = boxSize * 0.28

        var path = Path()
        // Each corner of the box and the direction its bracket arm points.
        let arms: [(corner: CGPoint, direction: CGVector)] = [
            (CGPoint(x: -1, y: -1), CGVector(dx: 1, dy: 0)), (CGPoint(x: -1, y: -1), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: 1, y: -1), CGVector(dx: -1, dy: 0)), (CGPoint(x: 1, y: -1), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: -1, y: 1), CGVector(dx: 1, dy: 0)), (CGPoint(x: -1, y: 1), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: 1, y: 1), CGVector(dx: -1, dy: 0)), (CGPoint(x: 1, y: 1), CGVector(dx: 0, dy: -1)),
        ]

        for (corner, direction) in arms {
            let start = CGPoint(x: cx + corner.x * half, y: cy + corner.y * half)
            path.move(to: start)
            path.addLine(
                to: CGPoint(
                    x: start.x + direction.dx * bracket,
                    y: start.y + direction.dy * bracket,
                ),
            )
        }

        return path
    }
}
