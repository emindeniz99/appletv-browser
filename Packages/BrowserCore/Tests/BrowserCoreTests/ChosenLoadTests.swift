import BrowserCore
import Foundation
import Testing

/// The process of the page on screen ended while the page the viewer had chosen was loading. WebKit dropped
/// that load, and the old page came back (docs/bugs/2027-01-02-chosen-page-dropped-when-the-old-one-ends.md).
@Suite struct ChosenLoadTests {
    private let old = URL(string: "https://heavy.example/feed")!
    private let next = URL(string: "https://news.example/story")!

    private func chosen(byViewer: Bool = true, method: String? = "GET") -> ChosenLoad {
        var load = ChosenLoad()
        load.started(next, byViewer: byViewer, method: method, isRedirect: false)
        return load
    }

    @Test("The page the viewer chose is loaded again, from the address they chose")
    func theChoiceWins() {
        var load = chosen()
        let moved = URL(string: "https://www.news.example/story?session=1")!
        load.started(moved, byViewer: true, method: "GET", isRedirect: true)
        #expect(load.resumes(loading: moved, committed: old, isLoading: true) == next)
    }

    @Test("A load the page started, and a form sent, do not count: the old page comes back")
    func onlyTheViewersGet() {
        var script = chosen(byViewer: false)
        #expect(script.resumes(loading: next, committed: old, isLoading: true) == nil)
        var form = chosen(method: "POST")
        #expect(form.resumes(loading: next, committed: old, isLoading: true) == nil)
        // The page's own load took the place of the viewer's.
        var replaced = chosen()
        replaced.started(old, byViewer: false, method: nil, isRedirect: false)
        #expect(replaced.resumes(loading: old, committed: old, isLoading: true) == nil)
    }

    @Test("Nothing waits after the page is there, after a failure, or for a jump within the page")
    func nothingWaits() {
        var there = chosen()
        there.committed()
        #expect(there.resumes(loading: next, committed: next, isLoading: true) == nil)
        var failed = chosen()
        failed.failed()
        #expect(failed.resumes(loading: old, committed: old, isLoading: false) == nil)
        var jump = ChosenLoad()
        let anchor = URL(string: "https://heavy.example/feed#more")!
        jump.started(anchor, byViewer: true, method: "GET", isRedirect: false)
        #expect(jump.resumes(loading: anchor, committed: old, isLoading: true) == nil)
    }

    @Test("A page that ends the process each time is tried once more, not for good")
    func onceMore() {
        var load = chosen()
        #expect(load.resumes(loading: next, committed: old, isLoading: true) == next)
        load.started(next, byViewer: true, method: "GET", isRedirect: false)
        #expect(load.resumes(loading: next, committed: old, isLoading: true) == nil)
        // Once a page came, the next choice has its own try.
        load.committed()
        load.started(next, byViewer: true, method: "GET", isRedirect: false)
        #expect(load.resumes(loading: next, committed: old, isLoading: true) == next)
    }
}
