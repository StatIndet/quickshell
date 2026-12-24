pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    readonly property string accountName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"
    readonly property string hostName: kernelName.text().trim() || configuredName.text().trim()
    readonly property string accountIdentity: hostName ? accountName + "@" + hostName : accountName

    // Keep the hostname used in existing backup paths, including transient hostnames.
    FileView {
        id: kernelName
        path: "/proc/sys/kernel/hostname"
        blockLoading: true
    }

    FileView {
        id: configuredName
        path: "/etc/hostname"
        blockLoading: true
        preload: false
    }
}
