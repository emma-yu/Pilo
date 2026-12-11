import SwiftUI

struct MarkdownInkRows: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]

    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private extension MarkdownInkColor {
    func tint(in scheme: ColorScheme) -> Color {
        switch self {
        case .highlighter: Color(red: 229 / 255, green: 213 / 255, blue: 32 / 255)
        case .red: scheme == .dark ? Color(red: 0.95, green: 0.47, blue: 0.44) : Color(red: 184 / 255, green: 75 / 255, blue: 74 / 255)
        case .blue: scheme == .dark ? Color(red: 0.52, green: 0.66, blue: 0.94) : Color(red: 56 / 255, green: 89 / 255, blue: 168 / 255)
        }
    }

    func name(_ lang: Language) -> String {
        switch self {
        case .highlighter: lang == .zh ? "荧光黄" : "Highlighter yellow"
        case .red: lang == .zh ? "朱砂红" : "Vermilion"
        case .blue: lang == .zh ? "墨水蓝" : "Ink blue"
        }
    }
}

struct MarkdownInkCanvas: View {
    let strokes: [MarkdownInkStroke]
    let frames: [Int: CGRect]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Canvas { context, _ in
                for stroke in strokes where stroke.color == .highlighter {
                    draw(stroke, in: context)
                }
            }
            .opacity(colorScheme == .dark ? 0.27 : 0.49)
            .blendMode(colorScheme == .dark ? .screen : .multiply)

            Canvas { context, _ in
                for stroke in strokes where stroke.color != .highlighter {
                    draw(stroke, in: context)
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func draw(_ stroke: MarkdownInkStroke, in context: GraphicsContext) {
        var path = Path()
        var dots = Path()
        var last: CGPoint?
        var hasSegment = false
        let radius = stroke.color.width / 2

        for point in stroke.points {
            if let position = point.position(in: frames) {
                if last != nil {
                    path.addLine(to: position)
                    hasSegment = true
                } else {
                    path.move(to: position)
                }
                last = position
            } else if let endpoint = last {
                if !hasSegment {
                    dots.addEllipse(in: CGRect(x: endpoint.x - radius, y: endpoint.y - radius,
                                               width: radius * 2, height: radius * 2))
                }
                last = nil
                hasSegment = false
            }
        }
        if let last, !hasSegment {
            dots.addEllipse(in: CGRect(x: last.x - radius, y: last.y - radius,
                                       width: radius * 2, height: radius * 2))
        }

        let tint = GraphicsContext.Shading.color(stroke.color.tint(in: colorScheme))
        context.stroke(path, with: tint, style: StrokeStyle(lineWidth: stroke.color.width, lineCap: .round, lineJoin: .round))
        context.fill(dots, with: tint)
    }
}

struct MarkdownInkControls: View {
    let lang: Language
    @Binding var tool: MarkdownInkTool?
    @Binding var pen: MarkdownInkColor
    let canUndo: Bool
    let undo: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var pickingColor = false

    private var penActive: Bool { tool == .pen(pen) }

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 0) {
                Button {
                    tool = penActive ? nil : .pen(pen)
                } label: {
                    VStack(spacing: 1) {
                        Image(systemName: "pencil.tip")
                            .font(.system(size: 14, weight: .medium))
                        Capsule().fill(pen.tint(in: colorScheme)).frame(width: 9, height: 2)
                    }
                    .frame(width: 29, height: 27)
                    .contentShape(Rectangle())
                }
                .help(lang == .zh ? "画笔" : "Pen")
                .accessibilityLabel(lang == .zh ? "画笔" : "Pen")
                .accessibilityValue(pen.name(lang))
                .accessibilityAddTraits(penActive ? .isSelected : [])

                Rectangle().fill(Color.piloGold.opacity(0.4)).frame(width: 1, height: 15)

                Button {
                    pickingColor.toggle()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .medium))
                        .frame(width: 20, height: 27)
                        .contentShape(Rectangle())
                }
                .help(lang == .zh ? "画笔颜色" : "Pen color")
                .accessibilityLabel(lang == .zh ? "画笔颜色" : "Pen color")
                .popover(isPresented: $pickingColor, arrowEdge: .top) { palette }
            }
            .background(penActive ? Color.piloGold.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.piloGold.opacity(0.28)))

            Button {
                tool = tool == .eraser ? nil : .eraser
            } label: {
                Image(systemName: "eraser")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 27, height: 27)
                    .contentShape(Rectangle())
                    .background(tool == .eraser ? Color.piloGold.opacity(0.16) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
            }
            .help(lang == .zh ? "橡皮擦" : "Eraser")
            .accessibilityLabel(lang == .zh ? "橡皮擦" : "Eraser")
            .accessibilityAddTraits(tool == .eraser ? .isSelected : [])

            if canUndo {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 24, height: 27)
                        .contentShape(Rectangle())
                }
                .keyboardShortcut("z", modifiers: [.command])
                .help(lang == .zh ? "撤销标注 (⌘Z)" : "Undo annotation (⌘Z)")
                .accessibilityLabel(lang == .zh ? "撤销标注" : "Undo annotation")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.inkSecondary)
    }

    private var palette: some View {
        VStack(spacing: 3) {
            ForEach(MarkdownInkColor.allCases, id: \.self) { color in
                Button {
                    pen = color
                    tool = .pen(color)
                    pickingColor = false
                } label: {
                    HStack(spacing: 10) {
                        Capsule().fill(color.tint(in: colorScheme))
                            .frame(width: 21, height: color == .highlighter ? 8 : color.width)
                            .frame(height: 12)
                        Text(color.name(lang)).font(.piloCaption)
                        Spacer(minLength: 10)
                        if pen == color {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .medium))
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                    .background(pen == color ? Color.piloGold.opacity(0.16) : .clear,
                                in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(pen == color ? .isSelected : [])
            }
        }
        .padding(7)
        .frame(minWidth: 145)
        .foregroundStyle(Color.inkPrimary)
        .background(Color.piloPaper)
    }
}
