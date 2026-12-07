import DesqueezeCore
import PhotosUI
import SwiftUI
import UIKit

/// Which edge the action bar sits on.
enum BarEdge {
    case bottom, trailing

    /// An open iPhone Duo held sideways gets the bar down its right side;
    /// everything else, an open Duo held upright included, gets it along the
    /// bottom.
    ///
    /// Apple publishes no API that says "this is a Duo" or "it is open", and
    /// does not publish its size classes, so this goes by the one thing that
    /// is published: the inner display is 1878 pixels on its short side, about
    /// 626 points, where the widest slab iPhone is 440. A phone whose window
    /// is at least `openDuoShortSide` points on its short side can only be an
    /// open Duo. Folded, its outer display is narrower than that.
    @MainActor
    static func resolve(for size: CGSize, idiom: UIUserInterfaceIdiom) -> BarEdge {
        let isOpenDuo = idiom == .phone && min(size.width, size.height) >= openDuoShortSide
        return isOpenDuo && size.width > size.height ? .trailing : .bottom
    }

    private static let openDuoShortSide: CGFloat = 520
}

// MARK: - Bottom: the system toolbar

/// The action bar as a standard bottom toolbar. The system supplies the Liquid
/// Glass, the grouping and the scroll-edge treatment; nothing here draws a
/// background.
struct BottomBarItems: ToolbarContent {
    let model: AppModel
    let panelShown: Bool
    /// An iPhone's bar, laid out in a row, holds the factor and four icons
    /// before the system starts hiding the trailing ones, Save first. There
    /// the queue's actions fold into one menu, so the result's stay in view.
    let folded: Bool

    /// The narrowest bar that holds every item side by side.
    static let fullWidth: CGFloat = 560

    var body: some ToolbarContent {
        // Grouped by what they act on: the queue, the correction, the result.
        // Icon items share a background; the factor is text, so it sits alone.
        if folded {
            ToolbarItem(placement: .bottomBar) { QueueMenu(model: model) }
        } else {
            ToolbarItemGroup(placement: .bottomBar) {
                PhotosButton(model: model)
                if model.hasContent { ClearButton(model: model) }
                if model.findsSqueezed { RescanButton(model: model) }
                SettingsButton(model: model)
            }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            FactorButton(model: model, panelShown: panelShown)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        if model.mode == .single {
            ToolbarItemGroup(placement: .bottomBar) {
                InspectButton(model: model)
                ShareButton(model: model)
            }
            ToolbarSpacer(.fixed, placement: .bottomBar)
        }
        ToolbarItem(placement: .bottomBar) {
            SaveButton(model: model)
                .buttonStyle(.glassProminent)
        }
    }
}

// MARK: - Trailing: the same actions, stacked

/// The action bar down the trailing edge, for an open iPhone Duo.
///
/// There is no system toolbar placement for this edge, so this is the one
/// place the app builds glass itself. It uses the system's glass button
/// styles rather than a hand-made effect, and one container so the pieces
/// render, and morph, as a single layer.
struct SideBar: View {
    let model: AppModel
    /// Room left at the top for the clock and status icons, which an open Duo
    /// draws in this same strip.
    var topClearance: CGFloat = 20
    /// The bar is as wide as the strip it shares with the status icons, so
    /// its buttons centre on the same line as the clock above them.
    var width: CGFloat = SideBar.minimumWidth

    /// How far left of the strip's middle the buttons sit. The status icons
    /// are not centred in the safe-area strip: the display's rounded corner
    /// pushes them inward, and the bar follows them.
    var centreShift: CGFloat = 0

    static let minimumWidth: CGFloat = 76

    /// The bar's width and top clearance for a window's safe area.
    static func metrics(trailingInset: CGFloat) -> (width: CGFloat, topClearance: CGFloat, centreShift: CGFloat) {
        let sharesStatusStrip = trailingInset > 20
        return (max(minimumWidth, trailingInset), sharesStatusStrip ? 124 : 20, sharesStatusStrip ? 7 : 0)
    }

    var body: some View {
        GlassEffectContainer(spacing: 14) {
            VStack(spacing: 14) {
                Group {
                    PhotosButton(model: model)
                    if model.hasContent { ClearButton(model: model) }
                    if model.findsSqueezed { RescanButton(model: model) }
                    SettingsButton(model: model)
                }
                .buttonStyle(.glass)

                Spacer(minLength: 0)

                // No factor button here: beside this bar the factor panel is
                // always on screen.

                if model.mode == .single {
                    Group {
                        InspectButton(model: model)
                        ShareButton(model: model)
                    }
                    .buttonStyle(.glass)
                }
                SaveButton(model: model)
                    .buttonStyle(.glassProminent)
            }
            .controlSize(.large)
            .buttonBorderShape(.circle)
            .padding(.top, topClearance)
            .padding(.bottom, 20)
            .padding(.trailing, centreShift * 2)
            .frame(width: width)
        }
    }
}

// MARK: - Sideways on a phone: the bar with the panel inside it

/// The action bar for a slab phone held sideways. There the system toolbar
/// leaves no room to grow, so the bar is drawn here, and the factor control
/// opens in its middle: the buttons either side slide out to the left and
/// right, and the slider takes the space they leave.
///
/// It floats over the photograph, so nothing beneath it moves.
struct LandscapeBar: View {
    let model: AppModel
    let open: Bool

    @Environment(\.displayCornerRadius) private var corner

    /// The height of the bar's buttons, measured, since the system sizes them.
    @State private var buttonHeight: CGFloat = 50

    /// The margin to the screen edge. Next to a rounded corner it is the
    /// same on the edge and the bottom, and sets each end button's centre on
    /// the corner's own centre: the corner radius less the button's radius.
    /// The two curves then share a centre, and the circle follows the corner.
    private var inset: CGFloat {
        corner > 0 ? max(corner - buttonHeight / 2, 6) : Brand.spacingMD
    }

    var body: some View {
        // A container of glass shapes melts any that sit within its spacing
        // of one another into a single blob, which shows as notches where two
        // buttons almost touch. Zero keeps every button its own shape.
        GlassEffectContainer(spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                HStack(spacing: 8) {
                    PhotosButton(model: model)
                    if model.hasContent { ClearButton(model: model) }
                    if model.findsSqueezed { RescanButton(model: model) }
                    SettingsButton(model: model)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonHeight = $0 }

                // The middle gives way to the panel. The two clusters stay
                // against the edges whether it is open or not: they only
                // ever move outward, never in toward the centre.
                Spacer(minLength: 0)
                if open {
                    HStack(alignment: .top, spacing: 8) {
                        FactorControl(model: model)
                        Button {
                            model.isFactorPanelOpen = false
                        } label: {
                            Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                                .foregroundStyle(Brand.primary)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        // A trace of the safelight red marks it as the way out.
                        .glassEffect(.regular.tint(Brand.error.opacity(Brand.closeTint)).interactive(), in: .circle)
                    }
                    .padding(.leading, 20)
                    .padding(.trailing, 10)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    .frame(maxWidth: 560)
                    .fixedSize(horizontal: false, vertical: true)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))
                    .layoutPriority(-1)
                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .bottom)))
                } else {
                    FactorButton(model: model, panelShown: false)
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    if model.mode == .single {
                        InspectButton(model: model)
                        ShareButton(model: model)
                    }
                    SaveButton(model: model)
                        .buttonStyle(.glassProminent)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, inset)
            .padding(.bottom, corner > 0 ? inset : 10)
        }
    }
}

// MARK: - The actions

/// The system photo picker, tied to the shared photo library only when that
/// is needed.
///
/// Giving the picker the shared library lets it report each photo's library
/// identifier, which the finder uses to learn from photos you correct. It
/// also makes the app open the photo library's database as soon as the picker
/// is on screen. On a Mac that database stays open while the app sits hidden,
/// and the system ends an app it must suspend while one is open
/// (exception code 0xDEAD10CC). So the library is used only while Find
/// squeezed photos is on, the one feature that needs the identifiers.
struct LibraryPhotosPicker<Label: View>: View {
    @Binding var selection: [PhotosPickerItem]
    let usesLibrary: Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
        if usesLibrary {
            PhotosPicker(selection: $selection, maxSelectionCount: nil, matching: .images,
                         photoLibrary: .shared(), label: label)
        } else {
            PhotosPicker(selection: $selection, maxSelectionCount: nil, matching: .images, label: label)
        }
    }
}

private struct PhotosButton: View {
    let model: AppModel
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        LibraryPhotosPicker(selection: $picked, usesLibrary: model.findsSqueezed) {
            Label("Choose photos", systemImage: "photo.on.rectangle.angled")
                .labelStyle(.iconOnly)
        }
        .disabled(model.isWorking)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await model.take(items)
                picked = []
            }
        }
    }
}

/// The queue's actions in one menu, for a bar too narrow to show them apart.
private struct QueueMenu: View {
    let model: AppModel
    @State private var isPicking = false
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        Menu {
            Button { isPicking = true } label: {
                Label("Choose photos", systemImage: "photo.on.rectangle.angled")
            }
            if model.hasContent {
                Button { model.reset() } label: { Label("Clear", systemImage: "xmark.circle") }
            }
            if model.findsSqueezed {
                Button { Task { await model.rescan() } } label: {
                    Label("Check recent photos", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(model.isScanning)
                Button { Task { await model.rescan(everything: true) } } label: {
                    Label("Recheck every recent photo", systemImage: "arrow.clockwise.circle")
                }
                .disabled(model.isScanning)
            }
            Button { model.isShowingSettings = true } label: { Label("Settings", systemImage: "gearshape") }
        } label: {
            Label("Photos and settings", systemImage: "ellipsis").labelStyle(.iconOnly)
        }
        .disabled(model.isWorking)
        .modifier(LibraryPicker(isPresented: $isPicking, selection: $picked, usesLibrary: model.findsSqueezed))
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await model.take(items)
                picked = []
            }
        }
    }
}

/// `LibraryPhotosPicker`, presented from somewhere other than its own button.
private struct LibraryPicker: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var selection: [PhotosPickerItem]
    let usesLibrary: Bool

    func body(content: Content) -> some View {
        if usesLibrary {
            content.photosPicker(isPresented: $isPresented, selection: $selection, maxSelectionCount: nil,
                                 matching: .images, photoLibrary: .shared())
        } else {
            content.photosPicker(isPresented: $isPresented, selection: $selection, maxSelectionCount: nil,
                                 matching: .images)
        }
    }
}

private struct ClearButton: View {
    let model: AppModel

    var body: some View {
        // Clearing puts the photos away; it deletes nothing, so no trash can
        // and no destructive styling.
        Button {
            model.reset()
        } label: {
            Label("Clear", systemImage: "xmark.circle").labelStyle(.iconOnly)
        }
        .disabled(model.isWorking)
    }
}

/// Checks recent photos again for ones that need correcting. It appears only
/// while that feature is switched on in Settings.
///
/// A tap runs the everyday check, which skips photos already looked at. A
/// long press offers the full one, which looks at all of them again. That is
/// the system's own idiom for a second action on a bar button, so it behaves
/// the same in the toolbar and in the side bar.
private struct RescanButton: View {
    let model: AppModel

    var body: some View {
        Menu {
            Button {
                Task { await model.rescan(everything: true) }
            } label: {
                Label("Recheck every recent photo", systemImage: "arrow.clockwise.circle")
            }
        } label: {
            if model.isScanning {
                ProgressView()
            } else {
                Label("Check recent photos", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(.iconOnly)
            }
        } primaryAction: {
            Task { await model.rescan() }
        }
        .disabled(model.isScanning || model.isWorking)
    }
}

private struct SettingsButton: View {
    let model: AppModel

    var body: some View {
        Button {
            model.isShowingSettings = true
        } label: {
            Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
        }
    }
}

/// The squeeze factor control's button, in the bottom bar: it shows the
/// factor, and pops the factor panel out and back.
private struct FactorButton: View {
    let model: AppModel
    let panelShown: Bool

    var body: some View {
        Button {
            model.isFactorPanelOpen.toggle()
        } label: {
            // With a batch whose photos differ, there is no one factor to show.
            Text(model.mode == .batch && model.selectionFactor == nil
                 ? "Mixed" : String(format: "%.2f×", model.mode == .batch
                    ? model.selectionFactor ?? model.session.squeeze.factor : model.session.squeeze.factor))
                .font(Brand.mono(15, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 4)
        }
        // Lit while its panel is open, as the one thing that closes it.
        .foregroundStyle(panelShown ? Brand.accent : Brand.primary)
        .accessibilityLabel("Squeeze factor")
        .accessibilityValue(String(format: "%.2f", model.session.squeeze.factor))
        .accessibilityAddTraits(panelShown ? .isSelected : [])
        .disabled(model.isWorking)
    }
}

/// The slider wired to the session: the factor it shows is the session's, and
/// moving it re-renders.
struct FactorControl: View {
    let model: AppModel
    @State private var factor: Double

    init(model: AppModel) {
        self.model = model
        _factor = State(initialValue: FactorSlider.clamped(model.session.squeeze.factor))
    }

    static func hasSuggestion(_ model: AppModel) -> Bool {
        model.mode == .single && model.suggestion != nil
    }

    var body: some View {
        VStack(spacing: 16) {
            if Self.hasSuggestion(model), let suggestion = model.suggestion {
                Button {
                    Task { await model.useSuggestion() }
                } label: {
                    Label(String(format: "Use %.2f×, read from faces", suggestion), systemImage: "face.dashed")
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.bordered)
            }

            AxisPicker(axis: Binding(get: { model.axis }, set: { new in Task { await model.use(axis: new) } }))

            FactorSlider(factor: $factor)
        }
        .onChange(of: factor) { _, new in
            Task { await model.use(factor: new) }
        }
        // The suggestion changes the factor from outside the slider.
        .onChange(of: model.session.squeeze.factor) { _, new in
            if abs(new - factor) > 0.004 { factor = FactorSlider.clamped(new) }
        }
    }
}

struct SheetDoneButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Done")
                .font(Brand.sans(15, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .tint(Brand.primary)
    }
}

/// Sizes a sheet to the height of its content.
private struct FittedSheet: ViewModifier {
    @State private var height: CGFloat = 220

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .presentationDetents([.height(height)])
    }
}

extension View {
    func fittedSheet() -> some View { modifier(FittedSheet()) }
}

/// The factor slider in a glass panel.
///
/// With a bottom bar it pops out over the photograph, just above the bar,
/// growing out of the factor button the way a folder opens on the Home
/// Screen. Nothing beneath it moves: it floats over the content and the bar
/// stays in reach. On an open Duo held sideways it is always on screen, in a
/// strip of its own under the photograph.
struct FactorPanel: View {
    let model: AppModel

    var body: some View {
        FactorControl(model: model)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .frame(maxWidth: 620)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .padding(.horizontal, Brand.spacingMD)
            .padding(.bottom, 10)
    }
}

/// How the panel arrives and leaves: scaled up from the button, sharpening
/// and fading in as it grows.
struct ZoomFromButton: ViewModifier {
    let progress: Double
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(0.12 + 0.88 * progress, anchor: anchor)
            .opacity(progress)
            .blur(radius: (1 - progress) * 10)
    }
}

extension AnyTransition {
    static func zoom(from anchor: UnitPoint) -> AnyTransition {
        .modifier(active: ZoomFromButton(progress: 0, anchor: anchor),
                  identity: ZoomFromButton(progress: 1, anchor: anchor))
    }
}

private struct InspectButton: View {
    let model: AppModel

    var body: some View {
        Button {
            model.isInspecting = true
        } label: {
            Label("Inspect", systemImage: "plus.magnifyingglass").labelStyle(.iconOnly)
        }
        .disabled(!model.session.hasPhoto)
    }
}

private struct ShareButton: View {
    let model: AppModel

    var body: some View {
        Button {
            Task { await model.perform { await model.share() } }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
        }
        .disabled(!model.session.hasPhoto || model.isWorking)
    }
}

/// The one tinted control: saving is what the app is for.
private struct SaveButton: View {
    let model: AppModel

    var body: some View {
        Button {
            Task {
                await model.perform {
                    if model.mode == .batch { await model.runBatch() } else { await model.saveToLibrary() }
                }
            }
        } label: {
            // The accent is pale, so what sits on it is the dark ground.
            if model.isWorking {
                ProgressView().tint(Brand.ground)
            } else {
                Label(model.mode == .batch ? "Save all to library" : "Save to library",
                      systemImage: "square.and.arrow.down")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Brand.ground)
            }
        }
        .tint(Brand.accent)
        .disabled(!model.hasContent || model.isWorking || (model.mode == .batch && model.batch.selectedCount == 0))
    }
}

// MARK: - Status

/// A suggestion or a result, shown once above the content.
struct StatusChip: View {
    let model: AppModel

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: 8) {
                if notice.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: notice.isError ? "exclamationmark.triangle" : "checkmark")
                }
                Text(notice.text)
            }
                .font(Brand.sans(13))
                .foregroundStyle(notice.isError ? Brand.error : Brand.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 12)
                .padding(.horizontal, Brand.spacingMD)
                .transition(.opacity)
        }
    }
}

// MARK: - Share sheet

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system share sheet. `ShareLink` wants its item up front; the export is
/// rendered on demand, so the sheet is presented once the file exists.
struct ActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
