import Foundation
import Observation

/// Many photographs corrected in one go.
///
/// Photos are held as a way to load them, not as bytes: a queue of 48MP frames
/// kept in memory at once would not fit, so each is loaded when its turn comes
/// and released when it is saved.
@MainActor @Observable
public final class BatchQueue<Renderer: FrameRenderer> {

    public struct Item: Identifiable, Sendable {
        public enum State: Equatable, Sendable {
            case waiting, working, done
            case failed(String)
        }
        public let id: UUID
        public let name: String
        public internal(set) var state: State = .waiting
        /// This photo's own factor, when it differs from the batch.
        public internal(set) var squeeze: Squeeze?
        /// Whether a factor change and a save take this photo in.
        public internal(set) var isSelected = true
        let load: @Sendable () async throws -> Data
    }

    public private(set) var items: [Item] = []

    private let renderer: Renderer
    public init(renderer: Renderer) { self.renderer = renderer }

    /// Queues a photo and returns its identity, so a caller can keep
    /// something of its own, a thumbnail say, against it.
    @discardableResult
    public func add(name: String, load: @escaping @Sendable () async throws -> Data) -> Item.ID {
        let item = Item(id: UUID(), name: name, load: load)
        items.append(item)
        return item.id
    }

    public func remove(_ id: Item.ID) { items.removeAll { $0.id == id } }
    public func clear() { items.removeAll() }

    public var finishedCount: Int { items.count(where: { $0.state == .done }) }
    public private(set) var isRunning = false

    /// Gives one photo its own factor; `nil` returns it to following the batch.
    public func setSqueeze(_ squeeze: Squeeze?, for id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].squeeze = squeeze
    }

    public func setSelected(_ selected: Bool, for id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isSelected = selected
    }

    public func selectAll(_ selected: Bool) {
        for index in items.indices { items[index].isSelected = selected }
    }

    public var selectedCount: Int { items.count(where: { $0.isSelected }) }

    /// A new factor for the selection. Selected photos take it. A photo left
    /// out that was following the batch is pinned to the factor it had, so
    /// that moving the slider does not reach it; one with its own keeps that.
    public func apply(_ new: Squeeze, replacing old: Squeeze) {
        for index in items.indices where items[index].state != .done {
            if items[index].isSelected {
                // A new factor does not change which way a photo was squeezed.
                items[index].squeeze = Squeeze(factor: new.factor, axis: items[index].squeeze?.axis ?? new.axis)
            } else if items[index].squeeze == nil {
                items[index].squeeze = old
            }
        }
    }

    /// A new axis for the selection. Each selected photo keeps its own factor
    /// (the batch's, if it had none); photos left out are held as they were.
    public func applyAxis(_ axis: Squeeze.Axis, replacing old: Squeeze) {
        for index in items.indices where items[index].state != .done {
            if items[index].isSelected {
                items[index].squeeze = Squeeze(factor: (items[index].squeeze ?? old).factor, axis: axis)
            } else if items[index].squeeze == nil {
                items[index].squeeze = old
            }
        }
    }

    /// Corrects each selected, unfinished photo and hands the result to `save`. A call
    /// made while a run is under way returns at once.
    public func run(squeeze: Squeeze, matte: Matte? = nil, saving save: (_ name: String, _ file: Data) async throws -> Void) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        // Walked by identity, not position: the list can change under a run,
        // and an index taken before an await may not mean the same photo after.
        for id in items.filter({ $0.isSelected && $0.state != .done }).map(\.id) {
            guard let item = items.first(where: { $0.id == id }) else { continue }
            setState(.working, for: id)
            do {
                let source = try await item.load()
                let own = item.squeeze ?? squeeze
                let frame = own.outputSize(for: try await renderer.size(of: source))
                let jpeg = try await renderer.export(source, squeeze: own, matte: matte)
                let file = CaptureMetadata.carry(from: source, onto: jpeg, size: matte?.outputSize(for: frame) ?? frame)
                try await save(Self.outputName(for: item.name, squeeze: own), file)
                setState(.done, for: id)
            } catch {
                setState(.failed(error.localizedDescription), for: id)
            }
        }
    }

    private func setState(_ state: Item.State, for id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
    }

    /// `IMG_0001.HEIC` at 1.5× → `IMG_0001_desqueeze_1_50x.jpg`, or `..._desqueeze_v1_50x.jpg` when vertical. The factor goes
    /// in the name without a dot, so it cannot be mistaken for an extension.
    static func outputName(for name: String, squeeze: Squeeze) -> String {
        let base = name.split(separator: ".").dropLast().joined(separator: ".")
        let tag = String(format: "%.2f", squeeze.factor).replacingOccurrences(of: ".", with: "_")
        // A vertical correction says so, so the two are never mistaken for each other.
        let axis = squeeze.axis == .vertical ? "v" : ""
        return "\(base.isEmpty ? name : base)_desqueeze_\(axis)\(tag)x.jpg"
    }
}
