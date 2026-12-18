import AppKit
import Testing
@testable import LunarApp

@Suite("Search Focus Dismissal Tests")
@MainActor
struct SearchFocusTests {
    private func makeTestWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 640, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func isResponderOwned(by control: NSView, in window: NSWindow) -> Bool {
        if let first = window.firstResponder as? NSView, first === control || first.isDescendant(of: control) {
            return true
        }
        if let textView = window.firstResponder as? NSTextView,
           let delegateView = textView.delegate as? NSView {
            return delegateView === control || delegateView.isDescendant(of: control)
        }
        return false
    }

    @Test("Click inside NSSearchField keeps focus; click outside resigns focus")
    func searchFieldClickAwayResignsFocus() {
        let window = makeTestWindow()
        defer { window.close() }

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root

        let searchField = NSSearchField(frame: NSRect(x: 400, y: 360, width: 200, height: 28))
        root.addSubview(searchField)

        #expect(window.makeFirstResponder(searchField))
        #expect(isResponderOwned(by: searchField, in: window))

        let insidePoint = CGPoint(x: 450, y: 374)
        #expect(SearchFocusController.shared.handleMouseDown(atWindowPoint: insidePoint, in: window) == false)
        #expect(isResponderOwned(by: searchField, in: window))

        let outsidePoint = CGPoint(x: 120, y: 120)
        #expect(SearchFocusController.shared.handleMouseDown(atWindowPoint: outsidePoint, in: window) == true)
        #expect(!isResponderOwned(by: searchField, in: window))
    }

    @Test("Registered inline search container resigns focus on click outside and keeps focus on click inside")
    func registeredInlineSearchContainerClickAway() {
        let window = makeTestWindow()
        defer { window.close() }

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root

        let container = NSView(frame: NSRect(x: 380, y: 320, width: 220, height: 30))
        let textField = NSTextField(frame: NSRect(x: 24, y: 4, width: 168, height: 22))
        container.addSubview(textField)
        root.addSubview(container)

        SearchFocusController.shared.registerContainer(container)
        defer { SearchFocusController.shared.unregisterContainer(container) }

        #expect(window.makeFirstResponder(textField))
        #expect(isResponderOwned(by: textField, in: window))

        // Click inside capsule padding/clear area (outside textField bounds, inside container)
        let insideContainerPoint = CGPoint(x: 390, y: 335)
        #expect(SearchFocusController.shared.handleMouseDown(atWindowPoint: insideContainerPoint, in: window) == false)
        #expect(isResponderOwned(by: textField, in: window))

        let outsidePoint = CGPoint(x: 100, y: 100)
        #expect(SearchFocusController.shared.handleMouseDown(atWindowPoint: outsidePoint, in: window) == true)
        #expect(!isResponderOwned(by: textField, in: window))
    }

    @Test("Unregistered NSTextField form editors keep focus on outside click-away check")
    func unregisteredFormFieldIsUntouched() {
        let window = makeTestWindow()
        defer { window.close() }

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root

        let formField = NSTextField(frame: NSRect(x: 40, y: 200, width: 240, height: 24))
        root.addSubview(formField)

        #expect(window.makeFirstResponder(formField))
        #expect(isResponderOwned(by: formField, in: window))

        let outsidePoint = CGPoint(x: 400, y: 100)
        #expect(SearchFocusController.shared.handleMouseDown(atWindowPoint: outsidePoint, in: window) == false)
        #expect(isResponderOwned(by: formField, in: window))
    }

    @Test("resignSearchFocus resigns search fields without touching form fields")
    func searchControlResign() {
        let window = makeTestWindow()
        defer { window.close() }

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root

        let searchField = NSSearchField(frame: NSRect(x: 40, y: 260, width: 200, height: 28))
        let formField = NSTextField(frame: NSRect(x: 40, y: 180, width: 200, height: 24))
        root.addSubview(searchField)
        root.addSubview(formField)

        #expect(window.makeFirstResponder(searchField))
        SearchFocusController.shared.resignSearchFocus(in: window)
        #expect(!isResponderOwned(by: searchField, in: window))

        #expect(window.makeFirstResponder(formField))
        SearchFocusController.shared.resignSearchFocus(in: window)
        #expect(isResponderOwned(by: formField, in: window))
    }
}
