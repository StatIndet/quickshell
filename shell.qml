//@ pragma UseQApplication
//@ pragma Env QT_WAYLAND_DISABLED_INTERFACES=zxdg_decoration_manager_v1
//@ pragma Env QT_WAYLAND_DECORATION=adwaita

import QtQuick
import Quickshell

ShellRoot {
    AppShell {}
}
