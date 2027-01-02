import SwiftUI
import Translation

/// Apple's own translation sheet for one chat message: it finds the message's language, offers the phone's, and lets the player pick another.
/// The words go to Apple, unless the player has set the phone to translate offline (the sheet says so itself the first time).
private struct Translate: View {
    let text: String, closed: () -> Void
    @State private var shown = false
    var body: some View {
        Color.clear.translationPresentation(isPresented: $shown, text: text)
            .onAppear { shown = true }
            .onChange(of: shown) { _, now in if !now { closed() } }
    }
}

/// Opens it over the chat, pointing at the message (x, y, width, height in the page) where the sheet is a popover.
@_cdecl("dm_chat_translate")
public func dmChatTranslate(_ page: UnsafeMutableRawPointer, _ text: UnsafePointer<CChar>, _ x: Double, _ y: Double, _ width: Double, _ height: Double) {
    let parent = Unmanaged<UIViewController>.fromOpaque(page).takeUnretainedValue()
    weak var old: UIViewController?
    let host = UIHostingController(rootView: Translate(text: String(cString: text)) {
        guard let h = old else { return }
        h.willMove(toParent: nil); h.view.removeFromSuperview(); h.removeFromParent()
    })
    old = host
    host.view.frame = CGRect(x: x, y: y, width: width, height: height)
    host.view.backgroundColor = .clear; host.view.isUserInteractionEnabled = false
    parent.addChild(host); parent.view.addSubview(host.view); host.didMove(toParent: parent)
}
