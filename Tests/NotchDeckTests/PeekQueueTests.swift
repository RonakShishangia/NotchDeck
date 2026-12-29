import Foundation
import Testing

@testable import NotchDeck

@Suite("Pop-up queue")
struct PeekQueueTests {
    private func passing(_ title: String) -> Peek { Peek(symbol: "music.note", title: title) }
    private func important(_ title: String, topic: String? = nil) -> Peek {
        Peek(symbol: "timer", title: title, priority: .important, topic: topic)
    }

    @Test func aNewTrackReplacesTheLastOne() {
        var queue = PeekQueue()
        queue.add(passing("a"), isOpen: false)
        queue.add(passing("b"), isOpen: false)
        #expect(queue.current?.title == "b")
        #expect(queue.waiting.isEmpty)
    }

    @Test func aTrackChangeNeverCoversSomethingImportant() {
        var queue = PeekQueue()
        queue.add(important("timer"), isOpen: false)
        queue.add(passing("track"), isOpen: false)
        #expect(queue.current?.title == "timer")
        #expect(queue.waiting.isEmpty)
    }

    @Test func importantPopUpsTakeTurns() throws {
        var queue = PeekQueue()
        queue.add(passing("track"), isOpen: false)
        queue.add(important("first"), isOpen: false)
        queue.add(important("second"), isOpen: false)
        #expect(queue.current?.title == "first")
        queue.finish(try #require(queue.current?.id))
        #expect(queue.current?.title == "second")
        queue.finish(try #require(queue.current?.id))
        #expect(queue.current == nil)
    }

    @Test func finishingAnOldPopUpLeavesTheCurrentOne() {
        var queue = PeekQueue()
        let old = passing("old")
        queue.add(old, isOpen: false)
        queue.add(passing("new"), isOpen: false)
        queue.finish(old.id)
        #expect(queue.current?.title == "new")
    }

    @Test func theSameTopicIsUpdatedNotRepeated() {
        var queue = PeekQueue()
        queue.add(important("a", topic: "x"), isOpen: false)
        queue.add(important("b", topic: "y"), isOpen: false)
        queue.add(important("a2", topic: "x"), isOpen: false)
        queue.add(important("b2", topic: "y"), isOpen: false)
        #expect(queue.current?.title == "a2")
        #expect(queue.waiting.map(\.title) == ["b2"])
        queue.remove(topic: "x")
        #expect(queue.current?.title == "b2")
    }

    @Test func openingTheNotchKeepsOnlyImportantOnes() {
        var queue = PeekQueue()
        queue.add(passing("track"), isOpen: false)
        queue.notchOpened()
        #expect(queue.current == nil)
        queue.add(important("timer"), isOpen: false)
        queue.notchOpened()
        #expect(queue.current?.title == "timer")
    }

    @Test func theQueueDoesNotGrowForever() {
        var queue = PeekQueue()
        for index in 0..<10 { queue.add(important("\(index)"), isOpen: false) }
        #expect(queue.waiting.count == PeekQueue.limit)
        #expect(queue.waiting.last?.title == "9")
    }

    @MainActor @Test func turningOffLiveActivityTurnsOffEveryPopUp() {
        let model = NotchModel()
        let before = model.showLiveActivity
        defer { model.showLiveActivity = before }
        model.showLiveActivity = true
        model.showPeek(important("timer"))
        #expect(model.peek != nil)
        model.showLiveActivity = false
        #expect(model.peek == nil)
        model.showPeek(important("AirDrop"))
        #expect(model.peek == nil)
    }
}
