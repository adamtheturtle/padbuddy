#if os(macOS)
    import SwiftUI

    /// Keeps the main window's dynamic toolbar out of AppKit's saved-frame
    /// restoration pass. The delegate opens the gate once launch has finished;
    /// each window also waits for its own initial layout to finish.
    @Observable
    final class WindowContentReadiness {
        static let shared = WindowContentReadiness()
        var isReady = false
    }

    struct WindowRestorationGate: ViewModifier {
        /// Open Main Window can create a new window long after the delegate
        /// finished launching. Keep the split toolbar out of that layout pass too.
        @State private var windowReady = false

        func body(content: Content) -> some View {
            if windowReady, WindowContentReadiness.shared.isReady {
                content
            } else {
                Color.clear.frame(minHeight: 420)
                    .onAppear {
                        DispatchQueue.main.async {
                            windowReady = true
                        }
                    }
            }
        }
    }
#endif
