import org.kde.ksysguard.sensors as KSysGuard

KSysGuard.Sensor {
    readonly property var reading: status === KSysGuard.Sensor.Ready ? value : null
}
