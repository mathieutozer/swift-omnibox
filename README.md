# Omnibox

A Spotlight-style command palette for macOS SwiftUI apps, built on the
[Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).
It is a searchable, sectioned, keyboard-navigable floating panel. Your app owns the
search: Omnibox debounces keystrokes and asks, you answer.

- Requires Swift 6 and macOS 15. The reducer and models also build for iOS 17, but the
  panel and views are macOS only.
- Styled with [DesignSystem](https://github.com/mathieutozer/swift-design-system), so the
  panel follows your app's theme through `@Environment(\.design)`.

## Installation

```swift
.package(url: "https://github.com/mathieutozer/swift-omnibox.git", from: "0.1.0"),
```

```swift
.product(name: "Omnibox", package: "swift-omnibox"),
```

## How it works

`OmniboxFeature` never searches by itself. The flow is:

1. Open the panel with `state.present(recents:)`, or browse a list with
   `state.present(emptyQuerySections:placeholder:)`.
2. As the user types, the feature waits 150 ms and sends `.delegate(.search(query))`.
3. Your reducer searches and answers with `state.receive(query:sections:)`. Answers for
   a query the user has typed past are ignored.
4. When the user picks a row, the feature sends `.delegate(.selected(item, alternate:))`.
   `alternate` is true for ⌘Return and ⌘-click.

## Usage

Scope the feature into a parent reducer and answer its search requests:

```swift
@Reducer
struct AppFeature {
  @ObservableState
  struct State {
    var omnibox = OmniboxFeature.State()
  }

  enum Action {
    case omnibox(OmniboxFeature.Action)
    case openOmniboxTapped
  }

  var body: some ReducerOf<Self> {
    Scope(state: \.omnibox, action: \.omnibox) { OmniboxFeature() }
    Reduce { state, action in
      switch action {
      case .openOmniboxTapped:
        state.omnibox.present(recents: [])
        return .none

      case .omnibox(.delegate(.search(let query))):
        let items = [
          OmniboxItem(
            id: "doc-1", title: "Quarterly report", subtitle: "Document",
            icon: .system("doc"), section: "Documents", score: 0.9)
        ].filter { $0.title.localizedCaseInsensitiveContains(query) }
        state.omnibox.receive(query: query, sections: OmniboxSection.grouping(items))
        return .none

      case .omnibox(.delegate(.selected(let item, let alternate))):
        // Open `item`, or do the alternate action when `alternate` is true.
        return .none

      case .omnibox:
        return .none
      }
    }
  }
}
```

Present the panel from a view:

```swift
ContentView()
  .omnibox(store: store.scope(state: \.omnibox, action: \.omnibox))
```

Use `.omniboxPanel(store:row:)` instead to draw your own rows.

## Items and sections

- `OmniboxItem.id` must be unique across everything shown at once.
- `OmniboxSection.grouping(_:)` groups items by `section`, sorts items by `score`
  (highest first), and orders sections by their best item. You can also build
  `OmniboxSection`s yourself, including `OmniboxSection.tiles(name:items:)` for a
  thumbnail grid.
- An item with `keepsPanelOpen` stays out of later results and leaves the panel open,
  for pickers that take several choices.

## License

MIT. See [LICENSE](LICENSE).
