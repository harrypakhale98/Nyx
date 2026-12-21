import SwiftUI

/// The parks' search: the system's field in the navigation bar, except in night vision and where panels are
/// solid (Reduce Transparency, Increase Contrast), where the column shows `VisionSearchField` over the list
/// instead. The system draws its prompt in a grey of its own that takes no color from the app: 2.2:1 through
/// night vision's red, 4.2:1 under Reduce Transparency. The text belongs to the window, so what is typed stays
/// as one field gives way to the other; the list keeps its place too, as only what is around it changes.
struct ParkSearch: ViewModifier {
    @Binding var text: String
    let palette: VisionPalette
    private var inline: Bool { palette.nightVision || palette.solid }
    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if inline { VisionSearchField(text: $text).padding(.horizontal, 16).padding(.vertical, 8) }
            content
        }
        // Behind the column rather than around it, so that turning it on or off never rebuilds the list.
        .background {
            if !inline {
                // Always shown: left to itself the system opens the window with search scrolled out of sight.
                Color.clear.accessibilityHidden(true)
                    .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search parks"))
            }
        }
    }
}

/// A search field in Nyx's own ink, its prompt in `muted`: the iPhone's `InlineSearchField`, for the headset.
struct VisionSearchField: View {
    @Environment(\.visionPalette) private var palette
    @Binding var text: String
    @FocusState private var focused: Bool
    private static let shape = RoundedRectangle(cornerRadius: 22)
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.muted).accessibilityHidden(true)
            ZStack(alignment: .leading) {
                // Drawn here, as the field's own placeholder takes the system's grey; VoiceOver hears it as the field's name.
                if text.isEmpty {
                    Text("Search parks").foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                TextField(text: $text, prompt: Text(verbatim: "")) { Text("Search parks") }
                    .textFieldStyle(.plain).foregroundStyle(palette.ink).tint(palette.ink)
                    .focused($focused).submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.words)
                    .accessibilityLabel(Text("Search parks"))
                    .accessibilityAddTraits(.isSearchField)
            }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(palette.muted).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(Text("Clear search"))
            }
        }
        // Capped at AX3 (still very large), as on the iPhone, so the prompt fits the column.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .padding(.leading, 16).padding(.trailing, text.isEmpty ? 16 : 4).frame(minHeight: 44)
        .background(palette.cardFill, in: Self.shape)
        .overlay(Self.shape.strokeBorder(palette.line, lineWidth: 1).allowsHitTesting(false))
        // The whole capsule takes the tap, not only the line of text.
        .contentShape(Self.shape).onTapGesture { focused = true }
    }
}

#if DEBUG
private struct SearchFieldPreview: View {
    @State var text = ""
    var palette = VisionPalette(nightVision: true)
    var body: some View {
        VisionSearchField(text: $text).padding().frame(width: 340)
            .environment(\.visionPalette, palette)
            .modifier(NightVisionFilter(enabled: palette.nightVision, red: palette.base.red))
            .background(palette.nightVision ? palette.nightPanel : palette.solidPanel)
    }
}
#Preview("Search field, night vision") { SearchFieldPreview() }
#Preview("Search field, night vision, text typed") { SearchFieldPreview(text: "Mesa") }
#Preview("Search field, Reduce Transparency") { SearchFieldPreview(palette: VisionPalette(solid: true)) }
#Preview("Search field, largest accessibility size") { SearchFieldPreview(text: "Mesa").dynamicTypeSize(.accessibility5) }
#endif
