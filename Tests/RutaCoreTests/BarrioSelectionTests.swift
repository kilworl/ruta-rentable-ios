import XCTest
@testable import RutaCore

final class BarrioSelectionTests: XCTestCase {
    private let square = [
        GeoPoint(lat: 0, lng: 0), GeoPoint(lat: 0, lng: 10),
        GeoPoint(lat: 10, lng: 10), GeoPoint(lat: 10, lng: 0)
    ]

    func testPointInsideAndOutsideSquare() {
        XCTAssertTrue(GeoPolygon.contains(GeoPoint(lat: 5, lng: 5), in: square))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: 15, lng: 5), in: square))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: 5, lng: -1), in: square))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: -0.1, lng: -0.1), in: square))
    }

    func testClosedPolygonAndDegenerateInput() {
        XCTAssertTrue(GeoPolygon.contains(GeoPoint(lat: 5, lng: 5), in: square + [square[0]]))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: 0, lng: 0), in: []))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: 1, lng: 1), in: Array(square.prefix(2))))
    }

    func testConcavePolygon() {
        // Forma de "U": el hueco central queda afuera.
        let u = [
            GeoPoint(lat: 0, lng: 0), GeoPoint(lat: 0, lng: 9), GeoPoint(lat: 9, lng: 9),
            GeoPoint(lat: 9, lng: 6), GeoPoint(lat: 3, lng: 6), GeoPoint(lat: 3, lng: 3),
            GeoPoint(lat: 9, lng: 3), GeoPoint(lat: 9, lng: 0)
        ]
        XCTAssertTrue(GeoPolygon.contains(GeoPoint(lat: 6, lng: 1.5), in: u))
        XCTAssertTrue(GeoPolygon.contains(GeoPoint(lat: 6, lng: 7.5), in: u))
        XCTAssertTrue(GeoPolygon.contains(GeoPoint(lat: 1.5, lng: 4.5), in: u))
        XCTAssertFalse(GeoPolygon.contains(GeoPoint(lat: 6, lng: 4.5), in: u))
    }

    func testThinningDropsClosePoints() {
        let pts: [(Double, Double)] = [(0, 0), (0.5, 0), (1, 0), (3, 0), (3.2, 0), (6, 0)]
        let thin = GeoPolygon.thinned(pts, minDistance: 2, x: { $0.0 }, y: { $0.1 })
        XCTAssertEqual(thin.map(\.0), [0, 3, 6])
    }

    func testLassoAroundCastellanaSelectsRealCatalogBarrios() {
        let catalog = BarrioCatalog.shared
        XCTAssertEqual(catalog.barrios.count, 210)
        // Lazo aproximado entre La Castellana y El Recreo (Cartagena).
        let lasso = [
            GeoPoint(lat: 10.402, lng: -75.492), GeoPoint(lat: 10.402, lng: -75.466),
            GeoPoint(lat: 10.383, lng: -75.466), GeoPoint(lat: 10.383, lng: -75.492)
        ]
        let inside = BarrioSelection.barrioIds(inside: lasso, from: catalog.barrios)
        XCTAssertTrue(inside.contains("la-castellana"))
        XCTAssertTrue(inside.contains("el-recreo"))
        XCTAssertFalse(inside.contains("bocagrande"))
        XCTAssertFalse(inside.contains("manga"))
        XCTAssertFalse(inside.contains("el-recreo-rural"))
    }

    private let all = ["a", "b", "c", "d", "e"]

    func testModeAddRemovesInsideFromBlocked() {
        let result = BarrioSelection.applying(.add, inside: ["b", "c"], allIds: all, blocked: ["a", "b", "c", "x"])
        XCTAssertEqual(result, ["a", "x"])
    }

    func testModeRemoveBlocksInsideWithoutDuplicates() {
        let result = BarrioSelection.applying(.remove, inside: ["c", "d", "a"], allIds: all, blocked: ["d", "x"])
        XCTAssertEqual(result, ["d", "x", "a", "c"])
    }

    func testModeOnlyTheseBlocksEverythingElse() {
        let result = BarrioSelection.applying(.onlyThese, inside: ["b", "d"], allIds: all, blocked: ["b", "x"])
        XCTAssertEqual(result, ["x", "a", "c", "e"])
        let allowed = Set(all).subtracting(result)
        XCTAssertEqual(allowed, ["b", "d"])
    }

    func testEmptyLassoChangesNothingExceptOnlyThese() {
        XCTAssertEqual(BarrioSelection.applying(.add, inside: [], allIds: all, blocked: ["a"]), ["a"])
        XCTAssertEqual(BarrioSelection.applying(.remove, inside: [], allIds: all, blocked: ["a"]), ["a"])
        XCTAssertEqual(BarrioSelection.applying(.onlyThese, inside: [], allIds: all, blocked: []), all)
    }

    func testGroupSetting() {
        XCTAssertEqual(BarrioSelection.setting(["a", "c"], allowed: false, blocked: ["c"]), ["c", "a"])
        XCTAssertEqual(BarrioSelection.setting(["a", "c"], allowed: true, blocked: ["a", "b", "c"]), ["b"])
    }

    func testMacroZone() {
        XCTAssertEqual(BarrioSelection.macroZone(of: "Industrial de la Bahía · UCG 14"), "Industrial de la Bahía")
        XCTAssertEqual(BarrioSelection.macroZone(of: "Centro"), "Centro")
    }

    func testBlockedListStillDrivesProfitCalculator() {
        // "Solo estos" alrededor de La Castellana debe vetar un destino en Bocagrande.
        let catalog = BarrioCatalog.shared
        let lasso = [
            GeoPoint(lat: 10.402, lng: -75.492), GeoPoint(lat: 10.402, lng: -75.466),
            GeoPoint(lat: 10.383, lng: -75.466), GeoPoint(lat: 10.383, lng: -75.492)
        ]
        let inside = BarrioSelection.barrioIds(inside: lasso, from: catalog.barrios)
        var config = TargetDestinationConfig(blockedBarrioIds: [])
        config.blockedBarrioIds = BarrioSelection.applying(
            .onlyThese, inside: inside, allIds: catalog.barrios.map(\.id), blocked: config.blockedBarrioIds
        )
        XCTAssertTrue(config.blockedBarrioIds.contains("bocagrande"))
        XCTAssertFalse(config.blockedBarrioIds.contains("la-castellana"))
    }
}
