import Foundation

enum MarkdownInkColor: String, CaseIterable, Codable {
    case highlighter, red, blue

    var width: CGFloat { self == .highlighter ? 12 : 2.5 }
}

struct MarkdownInkPoint: Codable, Equatable {
    let block: Int
    let offset: CGPoint

    func position(in frames: [Int: CGRect]) -> CGPoint? {
        guard let frame = frames[block] else { return nil }
        return CGPoint(x: frame.minX + offset.x, y: frame.minY + offset.y)
    }
}

struct MarkdownInkStroke: Codable, Equatable {
    let color: MarkdownInkColor
    var points: [MarkdownInkPoint]

    func erasing(from start: CGPoint, to end: CGPoint, in frames: [Int: CGRect]) -> [Self] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        let hitRadius = 9 + color.width / 2
        var fragments: [Self] = []
        var fragmentStart = points.startIndex
        for index in points.indices {
            guard let position = points[index].position(in: frames) else { continue }
            let x = position.x - start.x
            let y = position.y - start.y
            let t = lengthSquared > 0 ? min(1, max(0, (x * dx + y * dy) / lengthSquared)) : 0
            guard hypot(x - t * dx, y - t * dy) <= hitRadius else { continue }
            if fragmentStart < index {
                fragments.append(Self(color: color, points: Array(points[fragmentStart..<index])))
            }
            fragmentStart = index + 1
        }
        guard fragmentStart > points.startIndex else { return [self] }
        if fragmentStart < points.endIndex {
            fragments.append(Self(color: color, points: Array(points[fragmentStart...])))
        }
        return fragments
    }
}

struct MarkdownInkPage: Codable, Equatable {
    // Retain the line breaks on which the freehand paths were drawn.
    let width: CGFloat
    let strokes: [MarkdownInkStroke]
}

enum MarkdownInkTool: Equatable {
    case pen(MarkdownInkColor)
    case eraser
}

struct MarkdownInkGesture {
    let originalPage: MarkdownInkPage?
    let width: CGFloat
    let tool: MarkdownInkTool
    private(set) var strokes: [MarkdownInkStroke]
    private var addedStroke = false
    private var previousLocation: CGPoint?

    init(page: MarkdownInkPage?, width: CGFloat, tool: MarkdownInkTool) {
        originalPage = page
        self.width = width
        self.tool = tool
        strokes = page?.strokes ?? []
    }

    mutating func move(to location: CGPoint, in frames: [Int: CGRect]) {
        let start = previousLocation ?? location
        previousLocation = location
        switch tool {
        case .pen(let color):
            let distance = hypot(location.x - start.x, location.y - start.y)
            let steps = max(1, Int(ceil(distance / 3)))
            let samples = (0...steps).compactMap { step -> MarkdownInkPoint? in
                let ratio = CGFloat(step) / CGFloat(steps)
                let sample = CGPoint(x: start.x + (location.x - start.x) * ratio,
                                     y: start.y + (location.y - start.y) * ratio)
                guard let (block, frame) = frames.first(where: { $0.value.contains(sample) }) else { return nil }
                return MarkdownInkPoint(block: block, offset: CGPoint(x: sample.x - frame.minX,
                                                                     y: sample.y - frame.minY))
            }
            guard !samples.isEmpty else { return }
            if !addedStroke {
                strokes.append(MarkdownInkStroke(color: color, points: []))
                addedStroke = true
            }
            let index = strokes.count - 1
            for sample in samples where strokes[index].points.last != sample {
                strokes[index].points.append(sample)
            }
        case .eraser:
            strokes = strokes.flatMap { $0.erasing(from: start, to: location, in: frames) }
        }
    }

    var page: MarkdownInkPage? {
        guard strokes != (originalPage?.strokes ?? []) else { return originalPage }
        return MarkdownInkPage(width: width, strokes: strokes)
    }
}
