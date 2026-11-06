import ComposableArchitecture
import Testing

@testable import Omnibox

@MainActor
struct OmniboxFeatureTests {
  private func item(_ id: String, keepsOpen: Bool = false) -> OmniboxItem {
    OmniboxItem(
      id: id, title: id, icon: .system("circle"), section: "S", score: 1,
      keepsPanelOpen: keepsOpen)
  }

  @Test func typingDebouncesToOneSearch() async {
    let clock = TestClock()
    let store = TestStore(initialState: OmniboxFeature.State()) {
      OmniboxFeature()
    } withDependencies: {
      $0.continuousClock = clock
    }
    store.exhaustivity = .off

    await store.send(.binding(.set(\.query, "a")))
    await clock.advance(by: .milliseconds(100))
    await store.send(.binding(.set(\.query, "ab")))
    await clock.advance(by: OmniboxFeature.debounce)
    await store.receive(\.delegate.search) { $0.isSearching = true }
    store.assert { $0.query = "ab" }
  }

  @Test func staleAnswersAreIgnored() {
    var state = OmniboxFeature.State()
    state.query = "ab"
    state.receive(query: "a", sections: [OmniboxSection(name: "S", items: [item("x")])])
    #expect(state.sections.isEmpty)
    state.receive(query: "ab", sections: [OmniboxSection(name: "S", items: [item("x")])])
    #expect(state.visibleItems.map(\.id) == ["x"])
  }

  @Test func keepOpenChoiceRemovesRowAndKeepsPanelOpen() async {
    var state = OmniboxFeature.State()
    state.present(recents: [item("a", keepsOpen: true), item("b")])
    let store = TestStore(initialState: state) { OmniboxFeature() }
    store.exhaustivity = .off

    await store.send(.confirmKeyPressed(alternate: false))
    await store.receive(\.delegate.selected)
    #expect(store.state.isOpen)
    #expect(store.state.visibleItems.map(\.id) == ["b"])
  }

  @Test func normalChoiceClosesPanel() async {
    var state = OmniboxFeature.State()
    state.present(recents: [item("a")])
    let store = TestStore(initialState: state) { OmniboxFeature() }
    store.exhaustivity = .off

    await store.send(.itemTapped(item("a"), alternate: true))
    await store.receive(\.delegate.selected)
    #expect(!store.state.isOpen)
  }

  @Test func gridNavigationWrapsAndClamps() {
    let grid = OmniboxSection(
      name: "G", items: (0..<5).map { item("g\($0)") }, layout: .grid(columns: 2))
    #expect(OmniboxFeature.State.index(after: .right, from: 4, in: [grid]) == 0)
    #expect(OmniboxFeature.State.index(after: .left, from: 0, in: [grid]) == 4)
    #expect(OmniboxFeature.State.index(after: .down, from: 1, in: [grid]) == 3)
  }
}
