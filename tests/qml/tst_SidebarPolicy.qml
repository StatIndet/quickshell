import QtQuick
import QtTest
import "../../Common/SidebarPolicy.js" as SidebarPolicy

TestCase {
    name: "SidebarPolicy"

    function test_viewToggleState() {
        for (const [target, view] of [["dashboard", "info"], ["quicksettings", "settings"], ["weather",
                                                                                             "weather"]]) {
            verify(!SidebarPolicy.targetOpen(target, false, view));
            for (const current of ["info", "settings", "weather"])
                compare(SidebarPolicy.targetOpen(target, true, current), view === current);
        }
        compare(SidebarPolicy.targetOpen("drawer", true, "settings"), null);
        compare(SidebarPolicy.targetOpen("unknown", true, "weather"), null);
    }

    function test_targetAliases() {
        compare(SidebarPolicy.targetView("left"), "info");
        compare(SidebarPolicy.targetView("right"), "settings");
        compare(SidebarPolicy.targetView(" QuickSettings "), "settings");
        compare(SidebarPolicy.targetView(null), "");
    }

    function test_restorePosition() {
        compare(SidebarPolicy.normalizeSide(undefined, "left"), "left");
        compare(SidebarPolicy.normalizeSide("invalid", "left"), "left");
        compare(SidebarPolicy.normalizeSide("right", "left"), "right");
    }

    function test_parallaxFollowsPhysicalEdge() {
        verify(SidebarPolicy.edgeOpen("right", true, "right"));
        verify(!SidebarPolicy.edgeOpen("left", true, "right"));
        verify(!SidebarPolicy.edgeOpen("left", false, "left"));
    }
}
