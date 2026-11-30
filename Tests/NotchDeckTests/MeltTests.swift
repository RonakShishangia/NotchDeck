import CoreGraphics
import Foundation
import Testing

@testable import NotchDeck

private let collapsed = CGSize(width: 191, height: 32)
private let expanded = CGSize(width: 680, height: 254)

@Suite("Melt timing helpers")
struct MeltMathTests {
    @Test func segmentClampsToUnitRange() {
        #expect(MeltMath.seg(-1, 0, 1) == 0)
        #expect(MeltMath.seg(0.5, 0, 1) == 0.5)
        #expect(MeltMath.seg(2, 0, 1) == 1)
    }

    @Test func springStartsAtZeroAndSettlesAtOne() {
        #expect(MeltMath.spring(0, 0.6, 11) == 0)
        #expect(MeltMath.spring(-0.2, 0.6, 11) == 0)
        #expect(abs(MeltMath.spring(3, 0.6, 11) - 1) < 0.001)
    }

    @Test func springOvershootsLikeALiquid() {
        let peak = stride(from: 0.0, through: 1.0, by: 0.01).map { MeltMath.spring($0, 0.52, 12) }.max() ?? 0
        #expect(peak > 1.02)
        #expect(peak < 1.3)
    }

    @Test func easingEndpoints() {
        #expect(MeltMath.easeInOut(0) == 0)
        #expect(MeltMath.easeInOut(1) == 1)
        #expect(MeltMath.easeOutCubic(1) == 1)
    }
}

@Suite("Liquid notch states")
struct LiquidStateTests {
    @Test func openingStartsAsTheCollapsedNotch() {
        let state = LiquidState.opening(0, collapsed: collapsed, expanded: expanded)
        #expect(abs(state.width - collapsed.width) < 0.5)
        #expect(abs(state.height - collapsed.height) < 0.5)
        #expect(state.content == 0)
    }

    @Test func openingEndsExactlyAsTheExpandedPanel() {
        let state = LiquidState.opening(1, collapsed: collapsed, expanded: expanded)
        #expect(state.width == Double(expanded.width))
        #expect(state.height == Double(expanded.height))
        #expect(state.taper == 0)
        #expect(state.waveAmplitude == 0)
        #expect(state.heat == 0)
        #expect(state.content == 1)
        #expect(state.energy == 0, "melt-only light must be gone so the handoff to the static panel is seamless")
        #expect(state.drips.allSatisfy { $0.length < 0.001 })
    }

    @Test func openingDripsABeadFirst() {
        // 140 ms in, the bead hangs about 20 pt below the notch while the sheet hasn't spread yet.
        let state = LiquidState.opening(140.0 / 880.0, collapsed: collapsed, expanded: expanded)
        #expect((state.drips.first?.length ?? 0) > 15)
        #expect(state.width < Double(collapsed.width) + 30, "the sheet has only just started to spread")
        #expect(state.heat > 0.5)
    }

    @Test func closingStartsAsTheExpandedPanel() {
        let state = LiquidState.closing(0, collapsed: collapsed, expanded: expanded)
        #expect(abs(state.width - expanded.width) < 0.5)
        #expect(abs(state.height - expanded.height) < 0.5)
        #expect(state.content == 1)
        #expect(state.energy == 0)
    }

    @Test func closingEndsAsTheCollapsedNotch() {
        let state = LiquidState.closing(1, collapsed: collapsed, expanded: expanded)
        #expect(state.width == Double(collapsed.width))
        #expect(abs(state.height - collapsed.height) < 0.001)
        #expect(state.drops.isEmpty)
        #expect(state.content == 0)
    }

    @Test func closingPinchesOffThreeDrops() {
        let state = LiquidState.closing(0.5, collapsed: collapsed, expanded: expanded)
        #expect(state.drops.count == 3)
        #expect(state.drops.allSatisfy { $0.radius > 0 })
        #expect(state.content == 0)
    }
}

@Suite("Liquid outline")
struct LiquidShapeTests {
    private let canvas = CGRect(x: 0, y: 0, width: 800, height: 320)

    @Test func openOutlineMatchesThePanel() {
        let state = LiquidState.opening(1, collapsed: collapsed, expanded: expanded)
        let bounds = LiquidShape(state: state).path(in: canvas).boundingRect
        #expect(abs(bounds.width - expanded.width) < 1)
        #expect(abs(bounds.minY) < 0.001)
        #expect(abs(bounds.maxY - expanded.height) < 1)
        #expect(abs(bounds.midX - canvas.midX) < 0.5)
    }

    @Test func dropsMergeWithTheBodyInsteadOfPunchingHoles() {
        // Late in the close, drops are pulled back into the body; their centres must still be filled.
        let state = LiquidState.closing(0.8, collapsed: collapsed, expanded: expanded)
        let path = LiquidShape(state: state).path(in: canvas)
        for drop in state.drops where drop.radius > 1 {
            #expect(path.contains(CGPoint(x: canvas.midX + drop.x, y: drop.y)))
        }
    }

    @Test func degenerateStateGivesAnEmptyPathNotACrash() {
        var state = LiquidState.opening(0.5, collapsed: collapsed, expanded: expanded)
        state.taper = 10_000
        #expect(LiquidShape(state: state).path(in: canvas).isEmpty)
    }
}

@Suite("Melt driver")
@MainActor
struct MeltDriverTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func runProgressInterpolatesOverTheTimelineDuration() {
        let run = MeltDriver.Run(timeline: .opening, from: 0, to: 1, start: start, collapsed: collapsed)
        #expect(abs(run.duration - 0.88) < 0.0001)
        #expect(abs(run.progress(at: start.addingTimeInterval(0.44)) - 0.5) < 0.0001)
        #expect(run.progress(at: start.addingTimeInterval(5)) == 1)
        #expect(run.progress(at: start.addingTimeInterval(-1)) == 0)
    }

    @Test func closingMidOpenRewindsTheOpening() {
        let driver = MeltDriver()
        driver.open(collapsed: collapsed, at: start)
        driver.close(collapsed: collapsed, at: start.addingTimeInterval(0.44))
        let run = try! #require(driver.run)
        #expect(run.timeline == .opening)
        #expect(abs(run.from - 0.5) < 0.0001)
        #expect(run.to == 0)
        #expect(abs(run.duration - 0.44) < 0.0001)
    }

    @Test func reopeningMidRewindContinuesForward() {
        let driver = MeltDriver()
        driver.open(collapsed: collapsed, at: start)
        driver.close(collapsed: collapsed, at: start.addingTimeInterval(0.44))
        driver.open(collapsed: collapsed, at: start.addingTimeInterval(0.66))
        let run = try! #require(driver.run)
        #expect(run.timeline == .opening)
        #expect(abs(run.from - 0.25) < 0.0001)
        #expect(run.to == 1)
    }

    @Test func freshCloseUsesTheClosingTimeline() {
        let driver = MeltDriver()
        driver.close(collapsed: collapsed, at: start)
        let run = try! #require(driver.run)
        #expect(run.timeline == .closing)
        #expect(run.from == 0 && run.to == 1)
        #expect(abs(run.duration - 0.82) < 0.0001)
    }

    @Test func cancelStopsTheRun() {
        let driver = MeltDriver()
        driver.open(collapsed: collapsed, at: start)
        driver.cancel()
        #expect(driver.run == nil)
    }
}
