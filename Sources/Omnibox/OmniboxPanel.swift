// OmniboxPanel.swift — Omnibox
// Floating panel hosting `OmniboxView`, positioned near the top of the window that opened it.
// The hosting view uses `sizingOptions = []` (intrinsic sizing re-enters constraint layout and
// can crash), and resigning key dismisses, so clicking back into the host window closes it.
// That resign-key dismissal is the ONLY dismissal path: `hidesOnDeactivate` is off, since
// switching apps already resigns key (dismissing through the store), and AppKit's own
// hide-on-deactivate would otherwise hide the panel behind the store's back as well.

#if os(macOS)
import AppKit
import ComposableArchitecture
import SwiftUI

final class OmniboxWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  init() {
    super.init(
      contentRect: .zero,
      styleMask: [.titled, .fullSizeContentView],
      backing: .buffered,
      defer: true)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    isMovableByWindowBackground = true
    level = .floating
    isFloatingPanel = true
    hidesOnDeactivate = false
    backgroundColor = .windowBackgroundColor
    isReleasedWhenClosed = false
    animationBehavior = .utilityWindow
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true
  }

  /// Hosts `rootView` as the panel's content. The title bar is hidden but still there (it keeps
  /// the window's rounded corners and shadow), so its safe area is ignored — otherwise SwiftUI
  /// insets the field by the empty title bar's height.
  ///
  /// The hosting view sits inside a plain container rather than being the content view itself:
  /// in a SwiftUI-lifecycle app a content-view `NSHostingView` sizes its window to fit its root
  /// view below the title bar whatever its `sizingOptions`, which grew the panel and left the field
  /// centred too low.
  func host(_ rootView: AnyView) {
    let hosting = NSHostingView(rootView: rootView)
    hosting.sizingOptions = []
    hosting.safeAreaRegions = []
    hosting.autoresizingMask = [.width, .height]
    let container = NSView()
    container.addSubview(hosting)
    contentView = container
    hosting.frame = container.bounds
  }
}

@MainActor
final class OmniboxWindowController: NSObject, NSWindowDelegate {
  private var window: OmniboxWindow?
  private let store: StoreOf<OmniboxFeature>
  private let rootView: AnyView

  init(store: StoreOf<OmniboxFeature>, rootView: AnyView) {
    self.store = store
    self.rootView = rootView
  }

  func show(relativeTo parent: NSWindow?) {
    let window = self.window ?? makeWindow()
    let frame = parent?.frame ?? NSScreen.main?.visibleFrame ?? .zero
    let size = NSSize(width: OmniboxLayout.width, height: OmniboxLayout.height)
    window.setFrame(
      NSRect(
        x: frame.midX - size.width / 2, y: frame.maxY - size.height - 80,
        width: size.width, height: size.height),
      display: true)
    window.makeKeyAndOrderFront(nil)
  }

  func close() {
    window?.orderOut(nil)
  }

  func windowDidResignKey(_ notification: Notification) {
    guard store.isOpen else { return }
    store.send(.panelDismissed)
  }

  private func makeWindow() -> OmniboxWindow {
    let window = OmniboxWindow()
    window.delegate = self
    window.host(rootView)
    self.window = window
    return window
  }
}

struct OmniboxPanelModifier: ViewModifier {
  let store: StoreOf<OmniboxFeature>
  let makeRootView: () -> AnyView
  @State private var controller: OmniboxWindowController?

  func body(content: Content) -> some View {
    content
      .onChange(of: store.isOpen, initial: true) { _, isOpen in
        if isOpen {
          let controller =
            self.controller ?? OmniboxWindowController(store: store, rootView: makeRootView())
          self.controller = controller
          controller.show(relativeTo: NSApp.keyWindow ?? NSApp.mainWindow)
        } else {
          controller?.close()
        }
      }
      .onDisappear {
        controller?.close()
        controller = nil
      }
  }
}

extension View {
  /// Presents `store`'s omnibox in a floating panel with standard rows.
  public func omnibox(store: StoreOf<OmniboxFeature>) -> some View {
    omniboxPanel(store: store) { item, isSelected in
      OmniboxStandardRow(item: item, isSelected: isSelected)
    }
  }

  /// Presents `store`'s omnibox in a floating panel whenever `isOpen` is true.
  public func omniboxPanel<Row: View>(
    store: StoreOf<OmniboxFeature>,
    @ViewBuilder row: @escaping (OmniboxItem, _ isSelected: Bool) -> Row
  ) -> some View {
    modifier(
      OmniboxPanelModifier(
        store: store,
        makeRootView: { AnyView(OmniboxView(store: store, row: row)) }))
  }
}
#endif
