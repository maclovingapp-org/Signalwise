import AppKit
import SignalwiseCore
import SwiftUI

// Shared pieces of the dashboard look: tiles, buttons, search, segmented controls, badges and messages. The data
// displays (gauge, meters, dot matrix, bars) are in Instruments.swift.

// MARK: - Surfaces

/// Black behind a window's content, and on the window itself, so the title bar strip and the edges shown while
/// resizing are black too.
struct WindowSurface: View {
    var body: some View { Palette.window.background(WindowTint()).ignoresSafeArea() }

    private struct WindowTint: NSViewRepresentable {
        final class TintView: NSView {
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                window?.backgroundColor = .black
            }
        }
        func makeNSView(context: Context) -> TintView { TintView() }
        func updateNSView(_ view: TintView, context: Context) {}
    }
}

/// A tile's surface: graphite, lit very slightly from above, with a hairline edge.
private struct TileSurface: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(LinearGradient(colors: [Palette.panelTop, Palette.panel], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)), in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                                   lineWidth: Metrics.hairline)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// The app's look for a whole window: always dark, with the app's accent on native controls.
    func dashboard() -> some View {
        tint(Palette.accent).preferredColorScheme(.dark).environment(\.colorScheme, .dark)
    }

    func tileSurface(radius: CGFloat = Radius.tile) -> some View { modifier(TileSurface(radius: radius)) }
}

/// A tile on the window: a title row with an optional accessory, then its content.
struct Tile<Accessory: View, Content: View>: View {
    let title: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: Space.s) {
                    Text(title).type(.headline).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize()
                    Spacer(minLength: Space.s)
                    accessory
                }
                .padding(.leading, Metrics.tilePadding + 2)
                .padding(.trailing, 9)
                .frame(height: 46)
            }
            content
        }
        .tileSurface()
    }
}

// MARK: - Buttons

/// Buttons: a filled rounded rectangle, tinted when the action has a colour of its own (Scan Now, Pause), grey
/// otherwise. `compact` is for buttons inside tiles.
struct PillButtonStyle: ButtonStyle {
    var tint: Color?
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, tint: tint, compact: compact)
    }

    private struct Pill: View {
        let configuration: Configuration
        let tint: Color?
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: compact ? 8 : Radius.control, style: .continuous)
            configuration.label
                .type(.label, weight: tint == nil ? .medium : .semibold)
                .foregroundStyle(tint ?? Palette.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 10 : 13)
                .frame(minHeight: compact ? 26 : Metrics.barControlHeight)
                .background(tint.map { $0.opacity(0.2) } ?? Palette.raised, in: shape)
                .overlay { if hovering || configuration.isPressed { shape.fill(.white.opacity(configuration.isPressed ? 0.14 : 0.06)) } }
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(shape)
                .onHover { hovering = $0 && isEnabled }
        }
    }
}

/// A symbol-only top bar button with a tooltip and an accessible name.
struct BarIconButton: View {
    let title: String
    let glyph: Glyph
    let help: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: glyph.symbolName).font(.system(size: 14, weight: .semibold)).frame(width: 18)
        }
        .buttonStyle(PillButtonStyle(tint: tint))
        .help(help)
        .accessibilityLabel(title)
    }
}

/// A button with cut corners and a coloured outline, for what needs attention.
struct AlertButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        let shape = ChamferedRectangle(cut: 8)
        configuration.label
            .type(.label, weight: .semibold)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(tint.opacity(configuration.isPressed ? 0.3 : 0.12), in: shape)
            .overlay(shape.stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)).padding(0.75))
            .contentShape(shape)
    }
}

/// A rectangle with its corners cut off.
struct ChamferedRectangle: Shape {
    let cut: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = min(cut, rect.height / 2, rect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        path.closeSubpath()
        return path
    }
}

// MARK: - Controls

/// The search field in the top bar, with a clear button. ⌘F focuses it; Esc clears it.
struct SearchField: View {
    @Binding var text: String
    var prompt = "Search"
    var focus: FocusState<Bool>.Binding

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: Glyph.search.symbolName).foregroundStyle(Palette.ink3).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Palette.ink3))
                .textFieldStyle(.plain)
                .type(.body)
                .foregroundStyle(Palette.ink)
                .focused(focus)
                .onExitCommand { text = ""; focus.wrappedValue = false }
                .accessibilityLabel("Search networks")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: Glyph.clear.symbolName).foregroundStyle(Palette.ink3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .help("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Metrics.barControlHeight)
        .frame(minWidth: 170, idealWidth: 240, maxWidth: 280)
        .background(Palette.panel, in: shape)
        .overlay(shape.strokeBorder(focus.wrappedValue ? Palette.focus : Palette.rule, lineWidth: focus.wrappedValue ? 1.5 : 1))
    }
}

/// A row of mutually exclusive options in a dark well. Options can carry a symbol and a count.
struct Segmented<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        var glyph: Glyph?
        var count: Int?
    }

    let label: String
    let options: [Option]
    @Binding var selection: Value
    /// Stretch to the available width with equal segments (the inspector's tabs).
    var fills = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    HStack(spacing: 5) {
                        if let glyph = option.glyph { Image(systemName: glyph.symbolName).font(.system(size: 11, weight: .medium)) }
                        Text(option.title).type(.caption, weight: .medium).lineLimit(1)
                        if let count = option.count { Text("\(count)").type(.axis).foregroundStyle(selected ? Palette.mint : Palette.ink3) }
                    }
                    .fixedSize()
                    .foregroundStyle(selected ? Palette.ink : Palette.ink2)
                    .padding(.horizontal, fills ? 4 : 10)
                    .frame(maxWidth: fills ? .infinity : nil)
                    .frame(height: 24)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: Radius.track - 2, style: .continuous).fill(Palette.lifted)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityLabel(option.count.map { "\(option.title), \($0) networks" } ?? option.title)
            }
        }
        // Only the selected segment animates; whatever the selection shows elsewhere changes at once.
        .animation(Motion.quick(reduceMotion), value: selection)
        .padding(2)
        .background(Palette.inset, in: RoundedRectangle(cornerRadius: Radius.track, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

// MARK: - Small pieces

/// A glyph and label in a button.
struct GlyphLabel: View {
    let title: String
    let glyph: Glyph

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: glyph.symbolName).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
            Text(title)
        }
    }
}

/// An outlined badge in the colour of its meaning.
struct Badge: View {
    let text: String
    let tint: Color
    var monospaced = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
        Text(text).type(monospaced ? .axis : .caption, weight: .semibold).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(tint.opacity(0.1), in: shape)
            .overlay(shape.strokeBorder(tint.opacity(0.5), lineWidth: 1))
            .fixedSize()
    }
}

/// Small tracked capitals above a reading.
struct Overline: View {
    let text: String
    var glyph: Glyph?

    var body: some View {
        HStack(spacing: 4) {
            if let glyph { Image(systemName: glyph.symbolName).font(.system(size: 9, weight: .semibold)).accessibilityHidden(true) }
            Text(text.uppercased()).type(.overline).kerning(0.5).accessibilityLabel(text)
        }
        .foregroundStyle(Palette.ink2)
        .lineLimit(1)
    }
}

/// An empty, loading, error or permission state inside a tile: a symbol, a title, one sentence and an action,
/// centred in the tile that owns it.
struct PanelMessage<Actions: View>: View {
    let glyph: Glyph
    let title: String
    let message: String
    var tint: Color = Palette.ink2
    @ViewBuilder var actions: Actions

    init(glyph: Glyph, title: String, message: String, tint: Color = Palette.ink2, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.glyph = glyph
        self.title = title
        self.message = message
        self.tint = tint
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: glyph.symbolName).font(.system(size: 17, weight: .medium)).foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(Palette.inset, in: Circle())
                .accessibilityHidden(true)
            Text(title).type(.headline).foregroundStyle(Palette.ink).multilineTextAlignment(.center)
            Text(message).type(.body).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.s) { actions }.buttonStyle(PillButtonStyle(compact: true)).padding(.top, Space.xs)
        }
        .frame(maxWidth: 360)
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// A network's colour: a ring, filled with a halo when the network is kept in the graph.
struct Swatch: View {
    let color: Color
    var size: CGFloat = 10
    var filled = false

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: filled ? size / 2 : max(1.5, size * 0.2))
            .frame(width: size, height: size)
            .background { if filled { Circle().fill(color.opacity(0.28)).padding(-3) } }
        .accessibilityHidden(true)
    }
}

/// A horizontal hairline.
struct Rule: View {
    var body: some View { Rectangle().fill(Palette.rule).frame(height: Metrics.hairline) }
}
