// OmniboxItem.swift — Omnibox
// Rows are drawn by the host (see `OmniboxView`'s row builder), so an item only carries what
// the generic chrome needs.

import Foundation

/// One selectable omnibox row. `id` must be unique across everything shown at once — the host
/// maps it back to whatever the row stands for.
public struct OmniboxItem: Equatable, Hashable, Identifiable, Sendable {
  /// Stable identity; the host resolves the row's meaning from it.
  public var id: String
  /// Primary text.
  public var title: String
  /// Secondary text under the title.
  public var subtitle: String?
  /// Leading glyph.
  public var icon: OmniboxIcon
  /// Heading of the section this row is grouped under.
  public var section: String
  /// Relevance; higher sorts first. Sections are ordered by their best item.
  public var score: Double
  /// Row height hint for hosts that render previews.
  public var rowStyle: OmniboxRowStyle
  /// What ⌘Return does instead, shown on the selected row (e.g. "Reveal").
  public var alternateHint: String?
  /// Right-aligned hint, e.g. a keyboard shortcut ("⌘1").
  public var accessory: String?
  /// Character-offset ranges of `title` drawn emphasised, e.g. the matched words of a full-text
  /// snippet.
  public var titleEmphasis: [Range<Int>]
  /// Choosing the row leaves the panel open for another choice (a picker that takes several),
  /// instead of closing it: the row leaves the list and the query clears.
  public var keepsPanelOpen: Bool

  /// Creates an item.
  public init(
    id: String, title: String, subtitle: String? = nil, icon: OmniboxIcon, section: String,
    score: Double, rowStyle: OmniboxRowStyle = .standard, alternateHint: String? = nil,
    accessory: String? = nil, titleEmphasis: [Range<Int>] = [], keepsPanelOpen: Bool = false
  ) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
    self.icon = icon
    self.section = section
    self.score = score
    self.rowStyle = rowStyle
    self.alternateHint = alternateHint
    self.accessory = accessory
    self.titleEmphasis = titleEmphasis
    self.keepsPanelOpen = keepsPanelOpen
  }
}

/// A row's leading glyph.
public enum OmniboxIcon: Equatable, Hashable, Sendable {
  /// An SF Symbol name.
  case system(String)
  /// A literal emoji.
  case emoji(String)
}

/// Row height hint.
public enum OmniboxRowStyle: Equatable, Hashable, Sendable {
  /// A single-line row.
  case standard
  /// A taller row with room for a rendered preview.
  case tall
  /// A grid tile: a square thumbnail over the title (rows of a `.grid` section).
  case tile
}

/// An arrow key, as a direction to move the highlight.
public enum OmniboxMove: Equatable, Sendable {
  /// ↑
  case up
  /// ↓
  case down
  /// ←
  case left
  /// →
  case right
}

/// How a section lays out its rows.
public enum OmniboxSectionLayout: Equatable, Hashable, Sendable {
  /// One row per item.
  case list
  /// Tiles, `columns` to a row (e.g. a thumbnail picker).
  case grid(columns: Int)

  /// The thumbnail grid: four tiles to a row, which fills the panel's width.
  public static let tiles = OmniboxSectionLayout.grid(columns: 4)

  /// The tiles per row, or `nil` for a list.
  public var columns: Int? {
    if case .grid(let columns) = self { max(columns, 1) } else { nil }
  }
}

/// A titled group of rows.
public struct OmniboxSection: Equatable, Identifiable, Sendable {
  /// Section heading; also its identity.
  public var name: String
  /// Rows, best first.
  public var items: [OmniboxItem]
  /// How the rows are laid out.
  public var layout: OmniboxSectionLayout
  /// The section's identity (its name).
  public var id: String { name }

  /// Creates a section.
  public init(name: String, items: [OmniboxItem], layout: OmniboxSectionLayout = .list) {
    self.name = name
    self.items = items
    self.layout = layout
  }

  /// A grid of tiles: `items`, drawn as tiles (`OmniboxRowStyle.tile`), four to a row.
  public static func tiles(name: String, items: [OmniboxItem]) -> OmniboxSection {
    OmniboxSection(
      name: name,
      items: items.map { item in
        var item = item
        item.rowStyle = .tile
        return item
      },
      layout: .tiles)
  }

  /// Groups `items` by `section`. Items sort by score (desc) then title; sections sort by their
  /// best item's score (desc) then name, so the single best match is always the first row.
  public static func grouping(_ items: [OmniboxItem]) -> [OmniboxSection] {
    let bySection = Dictionary(grouping: items, by: \.section)
    return bySection.map { name, items in
      OmniboxSection(
        name: name,
        // Score descending, then title ascending.
        items: items.sorted { ($0.score, $1.title) > ($1.score, $0.title) })
    }
    .sorted { a, b in
      let sa = a.items.first?.score ?? 0
      let sb = b.items.first?.score ?? 0
      return sa != sb ? sa > sb : a.name < b.name
    }
  }
}
