pragma Singleton

import QtQuick
import Quickshell
import Clavis.Lyrics
import qs.Common

Singleton {
    id: root

    readonly property var player: MediaManager.active

    function playerIdentity(playerObject) {
        if (!playerObject)
            return "";

        const service = playerObject.dbusName || playerObject.busName || playerObject.identity || "";
        const uniqueId = playerObject.uniqueId === undefined ? "" : String(playerObject.uniqueId);
        return String(service) + ":" + uniqueId;
    }

    function sync() {
        const current = MediaManager.active;
        if (!current || !String(current.trackTitle || "").trim()) {
            Lyrics.clearTrack();
            return;
        }

        Lyrics.setTrack(String(current.trackArtist || ""), String(current.trackTitle || ""), String(
                            current.trackAlbum || ""), Number(current.length) > 0 ? Number(current.length) : 0,
                        root.playerIdentity(current));
    }

    readonly property var files: Lyrics.sourceFiles ?? []

    function provider(file) {
        return files.find(entry => entry.file === file);
    }

    function resolve(options) {
        if (!options.file)
            return options;
        const settings = provider(options.file)?.settings;
        // Never fall through to a previously saved direct URL if the file disappears.
        return Object.assign({}, settings, {
                                 enabled: !!settings && !!options.enabled,
                                 prefer: options.prefer !== false,
                                 simulate: !!options.simulate
                             });
    }

    function configure() {
        if (typeof Lyrics.configureSource === "function")
            Lyrics.configureSource(resolve(PersonalizationConfig.lyricsOptions));
    }

    onFilesChanged: configure()

    Connections {
        target: PersonalizationConfig
        function onLyricsOptionsChanged() {
            root.configure();
        }
    }

    function initialize() {
        root.sync();
    }

    Component.onCompleted: {
        if (typeof Lyrics.watchSources === "function")
            Lyrics.watchSources(Paths.configHome);
        root.configure();
        root.sync();
    }

    Connections {
        target: MediaManager

        function onActiveChanged() {
            root.sync();
        }
    }

    Connections {
        target: root.player
        ignoreUnknownSignals: true

        function onTrackTitleChanged() {
            root.sync();
        }
        function onTrackArtistChanged() {
            root.sync();
        }
        function onTrackAlbumChanged() {
            root.sync();
        }
        function onLengthChanged() {
            root.sync();
        }
        function onUniqueIdChanged() {
            root.sync();
        }
        function onIdentityChanged() {
            root.sync();
        }
    }
}
