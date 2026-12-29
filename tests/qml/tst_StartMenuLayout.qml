import QtQuick
import QtTest
import "../../Common/functions/StartMenuLayout.js" as Grid

TestCase {
    name: "StartMenuLayout"
    function roundTrip(groups) {
        return Grid.decode(JSON.stringify({
                                              schemaVersion: 1,
                                              groups: groups
                                          }));
    }
    function test_seed() {
        const pins = [
                  {
                      kind: "folder"
                  },
                  {
                      kind: "spacer"
                  }
              ];
        for (const id of ["a", "bad", "a", "b", "c", "d", "e", "f", "g"])
            pins.push({
                          kind: "app",
                          desktopId: id
                      });
        const groups = Grid.initial(pins, id => id === "bad" ? null : {
                                                                   id: id
                                                               });
        compare(groups[0].tiles.map(t => t.desktopId), ["a", "b", "c", "d", "e", "f"]);
        compare(groups[1].tiles.map(t => t.kind), ["weather", "calendar", "media"]);
        compare(roundTrip(groups), groups);
        compare(roundTrip([]), []);
        compare(roundTrip([
                              {
                                  id: "empty",
                                  name: "",
                                  tiles: []
                              }
                          ])[0].tiles, []);
        compare(Grid.initial([], () => null).length, 1);
    }
    function test_persisted_geometry() {
        const groups = Grid.initial([], () => null);
        for (const pair of [["small", 1, 1], ["medium", 2, 2], ["wide", 4, 2], ["large", 4, 4]]) {
            const tile = {
                kind: "weather",
                size: pair[0]
            };
            const result = Grid.place(groups, "live", tile, 9, 9);
            const saved = roundTrip(result)[0].tiles.find(t => t.kind === "weather");
            compare(saved.x, 9);
            compare(saved.y, 8 - pair[2]);
            compare(Grid.columns(saved), pair[1]);
            compare(Grid.height(saved), pair[2]);
        }
    }
    function test_move() {
        const groups = Grid.initial([
                                        {
                                            kind: "app",
                                            desktopId: "a"
                                        }
                                    ], id => ({
                                        id: id
                                    }));
        const before = JSON.stringify(groups);
        const moved = Grid.place(groups, "live", groups[0].tiles[0], 0, 0);
        compare(JSON.stringify(groups), before);
        compare(moved[0].tiles, []);
        compare(moved[1].tiles.find(t => t.kind === "calendar"), groups[1].tiles[1]);
        compare(moved[1].tiles.find(t => t.kind === "media"), groups[1].tiles[2]);
        compare(moved[1].tiles.find(t => t.kind === "weather").y, 4);
        compare(roundTrip(moved), moved);
    }
    function test_full_grid_and_invalid_data() {
        const group = {
            id: "full",
            name: "",
            tiles: []
        };
        for (let i = 0; i < 12; ++i)
            group.tiles.push({
                                 kind: "app",
                                 desktopId: String(i),
                                 size: "medium",
                                 x: (i % 3) * 2,
                                 y: Math.floor(i / 3) * 2
                             });
        const result = Grid.place([group], "full", {
                                      kind: "media",
                                      size: "large"
                                  }, 0, 0);
        verify(Grid.width(result[0]) > 6);
        compare(roundTrip(result), result);
        group.tiles[1].x = 0;
        compare(roundTrip([group]), null);
        compare(Grid.decode("broken"), null);
        compare(Grid.decode('{"schemaVersion":2,"groups":[]}'), null);
    }
}
