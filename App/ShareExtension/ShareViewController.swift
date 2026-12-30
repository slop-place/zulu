import SwiftUI

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel(
            items: extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? [],
            suggested: ShareSuggestion.place(in: extensionContext?.intent)
        ) { [weak self] outcome in
            switch outcome {
            case .sent: self?.extensionContext?.completeRequest(returningItems: nil)
            case .cancelled: self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        }
        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        // A stray swipe would throw away what was typed.
        isModalInPresentation = true
    }
}
