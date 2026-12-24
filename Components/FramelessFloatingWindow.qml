import QtQuick
import Quickshell

FloatingWindow {
    // Quickshell can recreate the backing window when the dialog reopens.
    Item {
        Window.onWindowChanged: {
            if (Window.window)
                Window.window.flags |= Qt.FramelessWindowHint;
        }
    }
}
