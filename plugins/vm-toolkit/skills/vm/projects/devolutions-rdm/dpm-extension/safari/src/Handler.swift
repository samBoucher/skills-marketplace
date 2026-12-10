import Foundation
import SafariServices
import os.log

// Safari's native-messaging endpoint for the web extension in ../Resources. The extension talks to DPM over its own
// channels, so this only answers browser.runtime.sendNativeMessage with an echo, as the Flutter app's handler did.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem
        let message = request?.userInfo?[SFExtensionMessageKey]

        os_log(.default, "Received message from browser.runtime.sendNativeMessage: %@", String(describing: message))

        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["echo": message]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
