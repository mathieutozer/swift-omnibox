// OmniboxFeature.swift — Omnibox
// A Spotlight-style query box. The host searches: this feature debounces keystrokes and asks via
// `.delegate(.search)`, and the host answers by calling `state.receive(query:sections:)`. The
// query keeps its case, and ⌘Return is an "alternate" confirm.

import ComposableArchitecture
import Foundation

/// A Spotlight-style query box with keyboard-driven result selection.
@Reducer
public struct OmniboxFeature {
  /// Omnibox state.
  @ObservableState
  public struct State: Equatable, Sendable {
    /// Whether the panel is showing.
    public var isOpen = false
    /// True between a keystroke and the host's answer.
    public var isSearching = false
    /// The text in the field (bound directly by the view).
    public var query = ""
    /// Rows shown while the query is empty.
    public var recents: [OmniboxItem] = []
    /// Results for `query`, best section first.
    public var sections: [OmniboxSection] = []
    /// Index into `visibleItems` of the highlighted row.
    public var selectedIndex = 0
    /// The field's placeholder.
    public var placeholder = Self.defaultPlaceholder
    /// Rows shown while the query is empty, in place of `recents` (a picker's browse list).
    public var emptyQuerySections: [OmniboxSection]?
    /// Ids of the rows chosen this session without closing the panel (`keepsPanelOpen`). They
    /// are not shown again, even when a later answer includes them.
    public var chosenItemIDs: Set<String> = []

    /// The default placeholder.
    public static let defaultPlaceholder = "Search"

    /// Creates an empty, hidden omnibox.
    public init() {}

    /// Whether the empty-query recents list is showing.
    public var showsRecents: Bool {
      query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The sections currently on screen, in display order.
    public var visibleSections: [OmniboxSection] {
      guard showsRecents else { return sections }
      if let emptyQuerySections { return emptyQuerySections }
      return recents.isEmpty ? [] : [OmniboxSection(name: "Recent", items: recents)]
    }

    /// The rows currently on screen, in display order.
    public var visibleItems: [OmniboxItem] {
      visibleSections.flatMap(\.items)
    }

    /// Whether the highlighted row is a grid tile, so ←/→ move the highlight rather than the
    /// field's cursor.
    public var selectionIsInGrid: Bool {
      guard selectedIndex >= 0 else { return false }
      var start = 0
      for section in visibleSections {
        if selectedIndex < start + section.items.count { return section.layout.columns != nil }
        start += section.items.count
      }
      return false
    }

    /// Where `move` takes the highlight from `index` in `sections` (flattened, as
    /// `visibleItems`). A list moves one row on ↑/↓ and ignores ←/→. In a grid, ←/→ step one
    /// tile, through every grid's tiles but never into a list (where ←/→ would be the field's
    /// and couldn't step back), wrapping at the ends; ↑/↓ move one row keeping the column, and
    /// past a grid's first or last row enter the neighbouring section — in the same column
    /// (clamped to its width) when that's a grid too. ↑/↓ wrap at both ends.
    static func index(after move: OmniboxMove, from index: Int, in sections: [OmniboxSection])
      -> Int
    {
      let counts = sections.map(\.items.count)
      let total = counts.reduce(0, +)
      guard total > 0 else { return 0 }
      var starts: [Int] = []
      var running = 0
      for count in counts {
        starts.append(running)
        running += count
      }
      guard
        let current = sections.indices.first(where: {
          index >= starts[$0] && index < starts[$0] + counts[$0]
        })
      else { return 0 }
      let columns = sections[current].layout.columns
      let width = columns ?? 1
      let local = index - starts[current]
      let count = counts[current]
      // A list has a single column, so entering a grid from one starts at its first column.
      let column = local % width
      switch move {
      case .left, .right:
        guard columns != nil else { return index }
        let tiles = sections.indices.filter { sections[$0].layout.columns != nil }
          .flatMap { starts[$0]..<(starts[$0] + counts[$0]) }
        guard let position = tiles.firstIndex(of: index) else { return index }
        let step = move == .right ? 1 : -1
        return tiles[((position + step) % tiles.count + tiles.count) % tiles.count]
      case .down:
        if local + width < count { return index + width }
        // The next row is shorter than this column: its last tile.
        if local / width < (count - 1) / width { return starts[current] + count - 1 }
        guard let next = sections.indices.first(where: { $0 > current && counts[$0] > 0 })
        else { return 0 }
        let nextWidth = sections[next].layout.columns ?? 1
        let target =
          sections[next].layout.columns == nil
          ? 0 : min(column, nextWidth - 1, counts[next] - 1)
        return starts[next] + target
      case .up:
        if local - width >= 0 { return index - width }
        guard let previous = sections.indices.last(where: { $0 < current && counts[$0] > 0 })
        else { return total - 1 }
        let previousCount = counts[previous]
        let previousWidth = sections[previous].layout.columns ?? 1
        let lastRowStart = (previousCount - 1) / previousWidth * previousWidth
        let target =
          sections[previous].layout.columns == nil ? 0 : min(column, previousWidth - 1)
        return starts[previous] + min(lastRowStart + target, previousCount - 1)
      }
    }

    /// The highlighted row, if any.
    public var selectedItem: OmniboxItem? {
      let items = visibleItems
      return items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    /// Shows the panel with an empty query and the given recents.
    public mutating func present(recents: [OmniboxItem]) {
      isOpen = true
      query = ""
      sections = []
      self.recents = recents
      selectedIndex = 0
      isSearching = false
      placeholder = Self.defaultPlaceholder
      emptyQuerySections = nil
      chosenItemIDs = []
    }

    /// Shows the panel with an empty query browsing `emptyQuerySections` (a picker).
    public mutating func present(emptyQuerySections: [OmniboxSection], placeholder: String) {
      present(recents: [])
      self.emptyQuerySections = emptyQuerySections
      self.placeholder = placeholder
    }

    /// The host's answer for `query`. Ignored when the user has typed on since.
    public mutating func receive(query: String, sections: [OmniboxSection]) {
      guard query == self.query else { return }
      self.sections = Self.removing(chosenItemIDs, from: sections)
      isSearching = false
      selectedIndex = 0
    }

    /// Takes a `keepsPanelOpen` row out of every list and clears the query for the next choice.
    /// Choosing from the browse list keeps the highlight's position (so Return chooses the row
    /// that moved up), clamped to what's left.
    mutating func keepOpen(choosing item: OmniboxItem) {
      chosenItemIDs.insert(item.id)
      if !showsRecents { selectedIndex = 0 }
      query = ""
      sections = []
      isSearching = false
      recents.removeAll { $0.id == item.id }
      emptyQuerySections = emptyQuerySections.map { Self.removing(chosenItemIDs, from: $0) }
      selectedIndex = max(0, min(selectedIndex, visibleItems.count - 1))
    }

    /// `sections` without the rows in `ids`, empty sections dropped.
    static func removing(_ ids: Set<String>, from sections: [OmniboxSection]) -> [OmniboxSection] {
      guard !ids.isEmpty else { return sections }
      return sections.compactMap { section in
        let items = section.items.filter { !ids.contains($0.id) }
        return items.isEmpty
          ? nil : OmniboxSection(name: section.name, items: items, layout: section.layout)
      }
    }
  }

  /// Omnibox actions.
  public enum Action: Equatable, Sendable, BindableAction {
    /// Field edits (`query` is bound directly by the view).
    case binding(BindingAction<State>)
    /// The user pressed Return; `alternate` is true for ⌘Return.
    case confirmKeyPressed(alternate: Bool)
    /// Delegate actions bubbled to the host.
    case delegate(Delegate)
    /// The user tapped a row; `alternate` is true for ⌘-click.
    case itemTapped(OmniboxItem, alternate: Bool)
    /// The user pressed an arrow key.
    case moveSelectionKeyPressed(OmniboxMove)
    /// The panel was dismissed (e.g. Escape, or clicking outside).
    case panelDismissed

    /// Messages for the host.
    @CasePathable
    public enum Delegate: Equatable, Sendable {
      /// Search for this (debounced, non-empty) query and answer via `receive(query:sections:)`.
      case search(String)
      /// The user chose a row; `alternate` is true for ⌘Return / ⌘-click.
      case selected(OmniboxItem, alternate: Bool)
    }
  }

  /// Keystroke debounce before asking the host to search.
  public static let debounce: Duration = .milliseconds(150)

  private enum CancelID { case search }

  @Dependency(\.continuousClock) var clock

  /// Creates the feature.
  public init() {}

  /// The feature's logic.
  public var body: some ReducerOf<Self> {
    BindingReducer()
      .onChange(of: \.query) { _, _ in
        Reduce { state, _ in
          state.selectedIndex = 0
          guard !state.showsRecents else {
            state.sections = []
            state.isSearching = false
            return .cancel(id: CancelID.search)
          }
          state.isSearching = true
          let query = state.query
          return .run { [clock] send in
            try await clock.sleep(for: Self.debounce)
            await send(.delegate(.search(query)))
          }
          .cancellable(id: CancelID.search, cancelInFlight: true)
        }
      }

    Reduce { state, action in
      switch action {
      case .binding, .delegate:
        return .none

      case .confirmKeyPressed(let alternate):
        guard let item = state.selectedItem else { return .none }
        return choose(item, alternate: alternate, state: &state)

      case .itemTapped(let item, let alternate):
        return choose(item, alternate: alternate, state: &state)

      case .moveSelectionKeyPressed(let move):
        guard !state.visibleItems.isEmpty else { return .none }
        state.selectedIndex = State.index(
          after: move, from: state.selectedIndex, in: state.visibleSections)
        return .none

      case .panelDismissed:
        guard state.isOpen else { return .none }
        state.isOpen = false
        state.isSearching = false
        return .cancel(id: CancelID.search)
      }
    }
  }

  private func choose(_ item: OmniboxItem, alternate: Bool, state: inout State) -> Effect<Action> {
    if item.keepsPanelOpen {
      state.keepOpen(choosing: item)
    } else {
      state.isOpen = false
      state.isSearching = false
    }
    return .concatenate(
      .cancel(id: CancelID.search),
      .send(.delegate(.selected(item, alternate: alternate)))
    )
  }
}
