import AppKit
import HeidrunCore
import SwiftUI
import Testing
@testable import HeidrunUI

@MainActor
@Suite("IsolatedTextEditor size")
struct IsolatedTextEditorTests {
    /// Height the editor gets when its container sizes itself to fit.
    private func editorHeight(in view: some View) throws -> CGFloat {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        return try #require(scrollView(in: hosting)).frame.height
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scrollView).first
    }

    @Test("the Send Message sheet has room for its text")
    func messageSheet() throws {
        let sheet = IMSendSheet(recipient: User(socket: 1, nickname: "Friend"), onSend: { _ in }, onDismiss: {})
        #expect(try editorHeight(in: sheet) == 120)
    }

    @Test("the editor stays between its minimum and maximum height")
    func respectsLimits() throws {
        func editor(minHeight: CGFloat, maxHeight: CGFloat? = nil) -> some View {
            IsolatedTextEditor(text: .constant(""), minHeight: minHeight, maxHeight: maxHeight).frame(width: 200)
        }
        #expect(try editorHeight(in: editor(minHeight: 90)) == 90)
        #expect(try editorHeight(in: editor(minHeight: 90).frame(height: 300)) == 300)
        #expect(try editorHeight(in: editor(minHeight: 90, maxHeight: 160).frame(height: 300)) == 160)
        #expect(try editorHeight(in: editor(minHeight: 0).frame(height: 50)) == 50)
    }
}
