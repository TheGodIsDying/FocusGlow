import SwiftUI

final class AppState: ObservableObject {
    @Published var isEnabled: Bool = true
    @Published var hasPermission: Bool = false
    @Published var currentAppName: String?
    @Published var highlightColor = Color(nsColor: HighlightNSView.defaultHighlightColor)
}
