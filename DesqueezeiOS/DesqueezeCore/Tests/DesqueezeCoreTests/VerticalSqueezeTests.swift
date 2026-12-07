import Foundation
import Testing
import DesqueezeCore

/// Vertical anamorphic: a lens turned on its side squeezes the picture's
/// height instead of its width, and the correction stretches the height.
@Suite("Vertical squeeze") @MainActor
struct VerticalSqueezeTests {
    let source = PixelSize(width: 4000, height: 3000)
    let photo = Fixture.jpeg(Fixture.app1(width: 6000, height: 4000))

    @Test("a horizontal squeeze widens and leaves the height; a vertical one heightens and leaves the width")
    func outputSize() {
        #expect(Squeeze(factor: 1.5).outputSize(for: source) == PixelSize(width: 6000, height: 3000))
        #expect(Squeeze(factor: 1.5, axis: .vertical).outputSize(for: source) == PixelSize(width: 4000, height: 4500))
    }

    @Test("the corrected frame's aspect follows the axis")
    func aspect() {
        #expect(Squeeze(factor: 1.5).aspectRatio(for: source) == 2.0)
        #expect(abs(Squeeze(factor: 1.5, axis: .vertical).aspectRatio(for: source) - 4000.0 / 4500.0) < 1e-9)
    }

    @Test("a picture's shape is scaled by the factor one way and by its inverse the other")
    func aspectMultiplier() {
        #expect(Squeeze(factor: 2).aspectMultiplier == 2)
        #expect(Squeeze(factor: 2, axis: .vertical).aspectMultiplier == 0.5)
    }

    @Test("the same factor on a different axis is a different correction")
    func equality() {
        #expect(Squeeze(factor: 1.5) == Squeeze(factor: 1.5, axis: .horizontal))
        #expect(Squeeze(factor: 1.5) != Squeeze(factor: 1.5, axis: .vertical))
    }

    @Test("a photo saved with no name of its own is named for its factor and direction")
    func fileName() {
        #expect(Squeeze(factor: 1.5).outputFileName == "desqueeze_1.50x.jpg")
        #expect(Squeeze(factor: 1.5, axis: .vertical).outputFileName == "desqueeze_v1.50x.jpg")
    }

    @Test("a typed factor keeps the axis it is typed for")
    func typed() {
        #expect(Squeeze(typed: "1,6", axis: .vertical) == Squeeze(factor: 1.6, axis: .vertical))
        #expect(Squeeze(typed: "1.6") == Squeeze(factor: 1.6))
    }

    @Test("switching a session to vertical re-renders on that axis and keeps the factor; later choices stay vertical")
    func sessionAxis() async {
        let session = EditorSession(renderer: FakeRenderer())
        await session.open(photo)
        await session.choose(.x150)

        await session.setAxis(.vertical)
        #expect(session.squeeze == Squeeze(factor: 1.5, axis: .vertical))
        #expect(session.preview == Rendered(factor: 1.5, longestEdge: 2400, axis: .vertical))
        #expect(session.outputSize == PixelSize(width: 6000, height: 6000))

        await session.choose(.x133)
        #expect(session.squeeze.axis == .vertical)
        await session.type("1.8")
        #expect(session.squeeze == Squeeze(factor: 1.8, axis: .vertical))
    }

    @Test("a vertical photo is named with a v in its factor")
    func naming() async {
        let queue = BatchQueue(renderer: FakeRenderer()), shelf = Shelf()
        queue.add(name: "a.jpg") { self.photo }
        queue.add(name: "b.jpg") { self.photo }
        queue.setSqueeze(Squeeze(factor: 1.5, axis: .vertical), for: queue.items[1].id)

        await queue.run(squeeze: Squeeze(factor: 2.0), saving: shelf.save)

        #expect(shelf.saved.map(\.name) == ["a_desqueeze_2_00x.jpg", "b_desqueeze_v1_50x.jpg"])
    }

    @Test("a new correction, axis and all, goes to the selected photos")
    func appliesAxis() {
        let queue = BatchQueue(renderer: FakeRenderer())
        queue.add(name: "a.jpg") { self.photo }
        queue.add(name: "b.jpg") { self.photo }
        queue.setSelected(false, for: queue.items[1].id)

        queue.apply(Squeeze(factor: 1.5, axis: .vertical), replacing: Squeeze(factor: 2.0))

        #expect(queue.items.map { $0.squeeze } == [Squeeze(factor: 1.5, axis: .vertical), Squeeze(factor: 2.0)])
    }

    @Test("a new factor keeps the axis a photo already has")
    func factorKeepsOwnAxis() {
        let queue = BatchQueue(renderer: FakeRenderer())
        queue.add(name: "a.jpg") { self.photo }
        queue.add(name: "b.jpg") { self.photo }
        queue.setSqueeze(Squeeze(factor: 1.33, axis: .vertical), for: queue.items[1].id)

        queue.apply(Squeeze(factor: 1.75), replacing: Squeeze(factor: 2.0))

        #expect(queue.items.map { $0.squeeze } == [Squeeze(factor: 1.75), Squeeze(factor: 1.75, axis: .vertical)])
    }

    @Test("changing the axis keeps each selected photo's factor; photos left out are not touched")
    func axisKeepsFactors() {
        let queue = BatchQueue(renderer: FakeRenderer())
        queue.add(name: "a.jpg") { self.photo }
        queue.add(name: "b.jpg") { self.photo }
        queue.add(name: "c.jpg") { self.photo }
        queue.setSqueeze(Squeeze(factor: 1.33), for: queue.items[1].id)
        queue.setSelected(false, for: queue.items[2].id)

        queue.applyAxis(.vertical, replacing: Squeeze(factor: 2.0))

        #expect(queue.items.map { $0.squeeze } == [
            Squeeze(factor: 2.0, axis: .vertical),   // followed the batch: takes the batch factor
            Squeeze(factor: 1.33, axis: .vertical),  // its own factor, new axis
            Squeeze(factor: 2.0),                    // left out: pinned as it was
        ])
    }
}
