// OmniboxView.swift — Omnibox
// The omnibox's field + grouped results. Generic over row content so hosts can render rich
// rows (previews, thumbnails); `OmniboxStandardRow` is the plain icon/title/subtitle row.

#if os(macOS)
import AppKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// Fixed omnibox panel geometry. The panel is a fixed size (see `OmniboxPanel`).
public enum OmniboxLayout {
  /// Panel width in points.
  public static let width: CGFloat = 560
  /// Panel height in points.
  public static let height: CGFloat = 460
  /// Side of a row's leading glyph.
  public static let iconSize: CGFloat = 22
  /// Size of an `OmniboxTallRow`'s leading preview.
  public static let tallPreviewSize = CGSize(width: 72, height: 56)
}

/// Accessibility identifiers for the omnibox.
public enum OmniboxA11y {
  /// The query field.
  public static let field = "omnibox.field"
  /// A result or recent row, suffixed with the row's stable id.
  public static func row(_ id: String) -> String { "omnibox.row.\(id)" }
}

/// The omnibox field and results list.
public struct OmniboxView<Row: View>: View {
  @Bindable var store: StoreOf<OmniboxFeature>
  let row: (OmniboxItem, Bool) -> Row
  @FocusState private var isFieldFocused: Bool
  @Environment(\.design) private var ds

  /// Creates the view; `row` draws one result given whether it is highlighted.
  public init(
    store: StoreOf<OmniboxFeature>,
    @ViewBuilder row: @escaping (OmniboxItem, _ isSelected: Bool) -> Row
  ) {
    self.store = store
    self.row = row
  }

  /// The view body.
  public var body: some View {
    VStack(spacing: 0) {
      field
      Divider()
      results
    }
    .frame(width: OmniboxLayout.width, height: OmniboxLayout.height, alignment: .top)
    .onAppear { isFieldFocused = true }
    .onKeyPress(.upArrow) {
      guard OmniboxKeyRouting.currentOwner == .omnibox else { return .ignored }
      store.send(.moveSelectionKeyPressed(.up))
      return .handled
    }
    .onKeyPress(.downArrow) {
      guard OmniboxKeyRouting.currentOwner == .omnibox else { return .ignored }
      store.send(.moveSelectionKeyPressed(.down))
      return .handled
    }
    // Plain ←/→ move between tiles; anywhere else, or with a modifier (⌥ word, ⌘ line,
    // ⇧ select), they stay the field's cursor keys. While an input method is composing, every
    // key below is the input method's (Return confirms the conversion, Escape cancels it, the
    // arrows move through it), so each one is `.ignored` then.
    .onKeyPress(.leftArrow, phases: [.down, .repeat]) { press in
      guard OmniboxKeyRouting.currentOwner == .omnibox, store.selectionIsInGrid,
        Self.movesTiles(press.modifiers)
      else { return .ignored }
      store.send(.moveSelectionKeyPressed(.left))
      return .handled
    }
    .onKeyPress(.rightArrow, phases: [.down, .repeat]) { press in
      guard OmniboxKeyRouting.currentOwner == .omnibox, store.selectionIsInGrid,
        Self.movesTiles(press.modifiers)
      else { return .ignored }
      store.send(.moveSelectionKeyPressed(.right))
      return .handled
    }
    .onKeyPress(.return, phases: .down) { press in
      guard OmniboxKeyRouting.currentOwner == .omnibox else { return .ignored }
      store.send(.confirmKeyPressed(alternate: press.modifiers.contains(.command)))
      return .handled
    }
    .onKeyPress(.escape) {
      guard OmniboxKeyRouting.currentOwner == .omnibox else { return .ignored }
      store.send(.panelDismissed)
      return .handled
    }
  }

  /// Whether an arrow press with `modifiers` moves between tiles: only with none of the
  /// editing modifiers held. AppKit flags every arrow key `.numericPad` (and Caps Lock may be
  /// on), so those don't count — checking for no modifiers at all ignored every plain arrow.
  static func movesTiles(_ modifiers: EventModifiers) -> Bool {
    modifiers.isDisjoint(with: [.shift, .option, .command, .control])
  }

  private var field: some View {
    HStack(spacing: ds.spacing.sm) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(ds.colors.textSecondary)
      TextField(store.placeholder, text: $store.query)
        .textFieldStyle(.plain)
        .font(ds.typography.title3)
        .focused($isFieldFocused)
        .accessibilityIdentifier(OmniboxA11y.field)
      if store.isSearching {
        ProgressView().controlSize(.small)
      }
    }
    .padding(ds.spacing.md)
  }

  private struct ResultGroup: Identifiable {
    let name: String
    let items: [OmniboxItem]
    let layout: OmniboxSectionLayout
    let offset: Int
    var id: String { name }
  }

  private var groups: [ResultGroup] {
    var offset = 0
    return store.visibleSections.map { section in
      defer { offset += section.items.count }
      return ResultGroup(
        name: section.name, items: section.items, layout: section.layout, offset: offset)
    }
  }

  @ViewBuilder private var results: some View {
    if !store.showsRecents, !store.isSearching, store.sections.isEmpty {
      ContentUnavailableView.search(text: store.query)
        .frame(maxHeight: .infinity)
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: ds.spacing.xxs) {
            ForEach(groups) { group in
              Text(group.name)
                .font(ds.typography.caption.weight(.semibold))
                .foregroundStyle(ds.colors.textSecondary)
                .padding(.horizontal, ds.spacing.sm)
                .padding(.top, ds.spacing.sm)
              if let columns = group.layout.columns {
                LazyVGrid(
                  columns: Array(
                    repeating: GridItem(.flexible(), spacing: ds.spacing.sm, alignment: .top),
                    count: columns),
                  alignment: .leading, spacing: ds.spacing.sm
                ) {
                  rows(group)
                }
                .padding(.horizontal, ds.spacing.xs)
              } else {
                rows(group)
              }
            }
          }
          .padding(ds.spacing.xs)
        }
        .onChange(of: store.selectedIndex) { _, index in
          let items = store.visibleItems
          guard items.indices.contains(index) else { return }
          proxy.scrollTo(items[index].id)
        }
      }
    }
  }

  private func rows(_ group: ResultGroup) -> some View {
    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
      row(item, group.offset + index == store.selectedIndex)
        .id(item.id)
        .accessibilityIdentifier(OmniboxA11y.row(item.id))
        .contentShape(Rectangle())
        .onTapGesture {
          store.send(.itemTapped(item, alternate: NSEvent.modifierFlags.contains(.command)))
        }
    }
  }
}

/// The title with `item.titleEmphasis` runs bold (`.stronglyEmphasized`); the rest keeps the
/// row's styling. Ranges outside the title are ignored. Shared by every row style — a thumbnail
/// row (`OmniboxTallRow`) must not silently drop the match highlight `OmniboxStandardRow` renders.
func omniboxTitleText(_ item: OmniboxItem) -> AttributedString {
  var attributed = AttributedString(item.title)
  let count = item.title.count
  for range in item.titleEmphasis where range.lowerBound >= 0 && range.upperBound <= count {
    let start = attributed.index(attributed.startIndex, offsetByCharacters: range.lowerBound)
    let end = attributed.index(attributed.startIndex, offsetByCharacters: range.upperBound)
    attributed[start..<end].inlinePresentationIntent = .stronglyEmphasized
  }
  return attributed
}

/// The plain row: icon, title, subtitle, and right-aligned hints.
public struct OmniboxStandardRow: View {
  let item: OmniboxItem
  let isSelected: Bool
  @Environment(\.design) private var ds

  /// Creates a row.
  public init(item: OmniboxItem, isSelected: Bool) {
    self.item = item
    self.isSelected = isSelected
  }

  /// The view body.
  public var body: some View {
    HStack(spacing: ds.spacing.sm) {
      icon
        .frame(width: OmniboxLayout.iconSize, height: OmniboxLayout.iconSize)
      VStack(alignment: .leading, spacing: 1) {
        Text(omniboxTitleText(item))
          .font(ds.typography.body)
          .foregroundStyle(ds.colors.textPrimary)
          .lineLimit(1)
        if let subtitle = item.subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(ds.typography.caption)
            .foregroundStyle(ds.colors.textSecondary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: ds.spacing.sm)
      OmniboxRowHints(item: item, isSelected: isSelected)
    }
    .omniboxRowChrome(isSelected: isSelected)
  }

  @ViewBuilder private var icon: some View {
    switch item.icon {
    case .system(let name):
      Image(systemName: name)
        .foregroundStyle(isSelected ? ds.colors.accent : ds.colors.textSecondary)
    case .emoji(let emoji):
      Text(emoji)
    }
  }
}

/// A standard-height row whose leading glyph is a host-drawn thumbnail (e.g. an avatar). When
/// the host has no image the slot is left blank, so titles stay aligned with the other
/// thumbnail rows.
public struct OmniboxThumbnailRow<Thumbnail: View>: View {
  let item: OmniboxItem
  let isSelected: Bool
  let thumbnail: Thumbnail
  @Environment(\.design) private var ds

  /// Creates a row with `thumbnail` in the icon slot.
  public init(item: OmniboxItem, isSelected: Bool, @ViewBuilder thumbnail: () -> Thumbnail) {
    self.item = item
    self.isSelected = isSelected
    self.thumbnail = thumbnail()
  }

  /// The view body.
  public var body: some View {
    HStack(spacing: ds.spacing.sm) {
      thumbnail
        .frame(width: OmniboxLayout.iconSize + 8, height: OmniboxLayout.iconSize + 8)
        .clipShape(RoundedRectangle(cornerRadius: ds.radius.xs))
      VStack(alignment: .leading, spacing: 1) {
        Text(omniboxTitleText(item))
          .font(ds.typography.body)
          .foregroundStyle(ds.colors.textPrimary)
          .lineLimit(1)
        if let subtitle = item.subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(ds.typography.caption)
            .foregroundStyle(ds.colors.textSecondary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: ds.spacing.sm)
      OmniboxRowHints(item: item, isSelected: isSelected)
    }
    .omniboxRowChrome(isSelected: isSelected)
  }
}

/// A taller row with a leading preview (e.g. a rendered thumbnail), for
/// hosts whose results need more than the plain icon/title/subtitle of `OmniboxStandardRow`.
public struct OmniboxTallRow<Preview: View>: View {
  let item: OmniboxItem
  let isSelected: Bool
  let preview: Preview
  @Environment(\.design) private var ds

  /// Creates a row; `preview` draws the leading thumbnail (`OmniboxLayout.tallPreviewSize`).
  /// The row doesn't clip it: the preview owns its shape, so its own corners and border show
  /// as drawn.
  public init(item: OmniboxItem, isSelected: Bool, @ViewBuilder preview: () -> Preview) {
    self.item = item
    self.isSelected = isSelected
    self.preview = preview()
  }

  /// The view body.
  public var body: some View {
    HStack(spacing: ds.spacing.sm) {
      preview
        .frame(
          width: OmniboxLayout.tallPreviewSize.width,
          height: OmniboxLayout.tallPreviewSize.height)
      VStack(alignment: .leading, spacing: ds.spacing.xxs) {
        Text(omniboxTitleText(item))
          .font(ds.typography.body)
          .foregroundStyle(ds.colors.textPrimary)
          .lineLimit(1)
        if let subtitle = item.subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(ds.typography.caption)
            .foregroundStyle(ds.colors.textSecondary)
            .lineLimit(2)
        }
      }
      Spacer(minLength: ds.spacing.sm)
      OmniboxRowHints(item: item, isSelected: isSelected)
    }
    .omniboxRowChrome(isSelected: isSelected)
  }
}

/// A grid tile: a square thumbnail over the title and up to two lines of subtitle. The host
/// draws the thumbnail; without one, the tile shows the row's icon large.
public struct OmniboxTile<Thumbnail: View>: View {
  let item: OmniboxItem
  let isSelected: Bool
  let thumbnail: Thumbnail?
  @Environment(\.design) private var ds

  /// Creates a tile with `thumbnail` filling its square.
  public init(item: OmniboxItem, isSelected: Bool, @ViewBuilder thumbnail: () -> Thumbnail) {
    self.item = item
    self.isSelected = isSelected
    self.thumbnail = thumbnail()
  }

  /// The view body.
  public var body: some View {
    VStack(alignment: .leading, spacing: ds.spacing.xs) {
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .overlay {
          if let thumbnail {
            thumbnail
          } else {
            OmniboxTileIcon(icon: item.icon)
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: ds.radius.md))
        .overlay(alignment: .bottomTrailing) {
          if isSelected, let hint = item.alternateHint {
            Text("⌘↩ \(hint)")
              .font(ds.typography.caption2)
              .foregroundStyle(ds.colors.textPrimary)
              .padding(.horizontal, ds.spacing.xs)
              .padding(.vertical, ds.spacing.xxs)
              .background(.regularMaterial, in: Capsule())
              .padding(ds.spacing.xs)
          }
        }
        .overlay {
          RoundedRectangle(cornerRadius: ds.radius.md)
            .strokeBorder(
              isSelected ? ds.colors.accent : ds.colors.separator,
              lineWidth: isSelected ? 3 : 1)
        }
      VStack(alignment: .leading, spacing: 1) {
        Text(omniboxTitleText(item))
          .font(ds.typography.callout.weight(.medium))
          .foregroundStyle(isSelected ? ds.colors.accent : ds.colors.textPrimary)
          .lineLimit(2)
        Text(item.subtitle ?? "")
          .font(ds.typography.caption)
          .foregroundStyle(ds.colors.textSecondary)
          .lineLimit(2, reservesSpace: true)
      }
    }
    .padding(ds.spacing.xs)
    .background(
      RoundedRectangle(cornerRadius: ds.radius.lg)
        .fill(isSelected ? ds.colors.accent.opacity(0.12) : Color.clear))
  }
}

extension OmniboxTile where Thumbnail == EmptyView {
  /// Creates a tile showing the row's icon large.
  public init(item: OmniboxItem, isSelected: Bool) {
    self.item = item
    self.isSelected = isSelected
    self.thumbnail = nil
  }
}

/// A tile's stand-in for a missing thumbnail: the row's icon, large, on a muted square. Public
/// so hosts can show it while their thumbnail loads.
public struct OmniboxTileIcon: View {
  let icon: OmniboxIcon
  let isCompact: Bool
  @Environment(\.design) private var ds

  /// Creates the stand-in for `icon`; `isCompact` sizes it for a row's icon slot rather than a
  /// tile.
  public init(icon: OmniboxIcon, isCompact: Bool = false) {
    self.icon = icon
    self.isCompact = isCompact
  }

  /// The view body.
  public var body: some View {
    ZStack {
      ds.colors.backgroundSecondary
      switch icon {
      case .system(let name):
        Image(systemName: name)
          .font(isCompact ? ds.typography.caption : ds.typography.largeTitle)
          .foregroundStyle(ds.colors.textTertiary)
      case .emoji(let emoji):
        Text(emoji).font(isCompact ? ds.typography.caption : ds.typography.largeTitle)
      }
    }
  }
}

/// The trailing alternate-action hint and accessory text shared by every row style.
private struct OmniboxRowHints: View {
  let item: OmniboxItem
  let isSelected: Bool
  @Environment(\.design) private var ds

  var body: some View {
    if isSelected, let hint = item.alternateHint {
      Text("⌘↩ \(hint)")
        .font(ds.typography.caption)
        .foregroundStyle(ds.colors.textSecondary)
    }
    if let accessory = item.accessory {
      Text(accessory)
        .font(ds.typography.caption.monospaced())
        .foregroundStyle(ds.colors.textSecondary)
    }
  }
}

/// The row padding and selection-highlight background shared by every omnibox row style.
private struct OmniboxRowChrome: ViewModifier {
  let isSelected: Bool
  @Environment(\.design) private var ds

  func body(content: Content) -> some View {
    content
      .padding(.horizontal, ds.spacing.sm)
      .padding(.vertical, ds.spacing.xs + ds.spacing.xxs)
      .background(
        RoundedRectangle(cornerRadius: ds.radius.md)
          .fill(isSelected ? ds.colors.accent.opacity(0.18) : Color.clear))
  }
}

extension View {
  /// The row padding and selection-highlight background shared by every omnibox row style.
  fileprivate func omniboxRowChrome(isSelected: Bool) -> some View {
    modifier(OmniboxRowChrome(isSelected: isSelected))
  }
}

#Preview {
  var state = OmniboxFeature.State()
  state.isOpen = true
  state.query = "ma"
  state.sections = [
    OmniboxSection(
      name: "People",
      items: [
        OmniboxItem(
          id: "e1", title: "Maria", subtitle: "Contact", icon: .system("person"),
          section: "People", score: 0.8),
        OmniboxItem(
          id: "e2", title: "Marketing Office", subtitle: "Place",
          icon: .system("mappin.and.ellipse"), section: "People", score: 0.8),
      ]),
    OmniboxSection(
      name: "Commands",
      items: [
        OmniboxItem(
          id: "m1", title: "Zoom to Fit", icon: .system("arrow.up.left.and.arrow.down.right"),
          section: "Commands", score: 0.4, accessory: "⌘1")
      ]),
  ]
  return OmniboxView(store: Store(initialState: state) { OmniboxFeature() }) { item, selected in
    OmniboxStandardRow(item: item, isSelected: selected)
  }
}

#Preview("Tall Row") {
  VStack(spacing: 2) {
    OmniboxTallRow(
      item: OmniboxItem(
        id: "p1", title: "Report", subtitle: "Quarterly summary",
        icon: .system("doc.richtext"), section: "Documents", score: 0.9, rowStyle: .tall,
        accessory: "⌘4"),
      isSelected: true
    ) {
      RoundedRectangle(cornerRadius: 6).fill(.quaternary)
    }
    OmniboxTallRow(
      item: OmniboxItem(
        id: "p2", title: "Photo 12", subtitle: "Harbor at dusk",
        icon: .system("photo"), section: "Photos", score: 0.4, rowStyle: .tall),
      isSelected: false
    ) {
      RoundedRectangle(cornerRadius: 6).fill(.tertiary)
    }
  }
  .padding(6)
  .frame(width: OmniboxLayout.width)
}

#Preview("Snippet Row") {
  VStack(spacing: 2) {
    OmniboxStandardRow(
      item: OmniboxItem(
        id: "p1", title: "the harbor lights and rain",
        subtitle: "Note",
        icon: .system("text.alignleft"), section: "Notes", score: 0.9,
        titleEmphasis: [5..<11, 23..<27]),
      isSelected: true
    )
    OmniboxStandardRow(
      item: OmniboxItem(
        id: "p2", title: "beautiful café",
        subtitle: "Note",
        icon: .system("text.alignleft"), section: "Notes", score: 0.8,
        titleEmphasis: [10..<13]),
      isSelected: false
    )
  }
  .padding(6)
  .frame(width: OmniboxLayout.width)
}
#endif
