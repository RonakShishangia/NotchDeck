import Foundation
import SwiftUI

enum MeltTimeline {
    case opening, closing

    /// Full-length durations from the approved design (Melt transition v2).
    var duration: TimeInterval { self == .opening ? 0.88 : 0.82 }
}

/// Runs the melt transition when the notch opens or closes. A run plays one timeline between two
/// progress values, so an interrupted melt rewinds from where it is instead of jumping.
@MainActor
final class MeltDriver: ObservableObject {
    struct Run {
        let id = UUID()
        var timeline: MeltTimeline
        var from: Double
        var to: Double
        var start: Date
        var collapsed: CGSize

        var duration: TimeInterval { abs(to - from) * timeline.duration }

        func progress(at date: Date) -> Double {
            guard duration > 0 else { return to }
            let fraction = min(1, max(0, date.timeIntervalSince(start) / duration))
            return from + (to - from) * fraction
        }
    }

    @Published private(set) var run: Run?

    #if DEBUG
        /// Fixed frame for `--snapshot` renders.
        var debugFrame: (timeline: MeltTimeline, progress: Double, collapsed: CGSize)?
    #endif

    private var finishWork: DispatchWorkItem?

    func open(collapsed: CGSize, at now: Date = Date()) {
        begin(towardOpen: true, collapsed: collapsed, now: now)
    }

    func close(collapsed: CGSize, at now: Date = Date()) {
        begin(towardOpen: false, collapsed: collapsed, now: now)
    }

    func cancel() {
        finishWork?.cancel()
        run = nil
    }

    private func begin(towardOpen: Bool, collapsed: CGSize, now: Date) {
        var next: Run

        if let current = run {
            let progress = current.progress(at: now)
            switch (current.timeline, towardOpen) {
            case (.opening, true):
                next = Run(timeline: .opening, from: progress, to: 1, start: now, collapsed: current.collapsed)
            case (.opening, false):
                // Closing mid-open: play the opening backwards from here.
                next = Run(timeline: .opening, from: progress, to: 0, start: now, collapsed: current.collapsed)
            case (.closing, true):
                // Opening mid-close: un-melt back to open.
                next = Run(timeline: .closing, from: progress, to: 0, start: now, collapsed: current.collapsed)
            case (.closing, false):
                next = Run(timeline: .closing, from: progress, to: 1, start: now, collapsed: current.collapsed)
            }
        } else {
            next = Run(timeline: towardOpen ? .opening : .closing, from: 0, to: 1, start: now, collapsed: collapsed)
        }

        finishWork?.cancel()
        guard next.duration > 0.001 else {
            run = nil
            return
        }
        run = next

        let id = next.id
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if self?.run?.id == id { self?.run = nil }
            }
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.duration + 0.03, execute: work)
    }
}
