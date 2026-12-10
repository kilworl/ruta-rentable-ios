import XCTest
@testable import RutaCore

final class RutaCoreTests: XCTestCase {
    func testAcceptsProfitableOfferInsideAllowedSectors() {
        let lines = [
            "UberX · Exclusivo",
            "$ 16.500",
            "4 min (1.1 km)",
            "Av San Martin, Bocagrande",
            "11 min (3.8 km)",
            "Calle Real, Manga"
        ]
        let offer = OfferParser.parse(lines: lines)
        XCTAssertNotNil(offer)
        guard let offer else { return }

        XCTAssertEqual(offer.platform, .uber)
        XCTAssertEqual(offer.grossFare, 16500)
        XCTAssertEqual(offer.totalKm, 4.9, accuracy: 0.01)

        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: DriverEconomics(),
            zones: SectorZone.defaultCartagena,
            filterSettings: SectorFilterSettings(strictMode: true, checkPickup: true, checkDropoff: true)
        )

        XCTAssertEqual(verdict.decision, .accept)
        XCTAssertTrue(verdict.sectorMatch.passed)
        XCTAssertEqual(verdict.sectorMatch.pickupSector, "Bocagrande")
        XCTAssertEqual(verdict.sectorMatch.dropoffSector, "Manga")
        XCTAssertGreaterThan(verdict.netProfit, 10000)
    }

    func testRejectsBlockedSectorEvenWithHighFare() {
        let lines = [
            "DiDi Express",
            "$ 35.000",
            "3 min (0.8 km)",
            "Centro Historico, Torre del Reloj",
            "20 min (10.0 km)",
            "El Pozon, Cartagena"
        ]
        let offer = OfferParser.parse(lines: lines)
        XCTAssertNotNil(offer)
        guard let offer else { return }

        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: DriverEconomics(),
            zones: SectorZone.defaultCartagena,
            filterSettings: SectorFilterSettings(strictMode: true, checkPickup: true, checkDropoff: true)
        )

        XCTAssertEqual(verdict.decision, .reject)
        XCTAssertFalse(verdict.sectorMatch.passed)
        XCTAssertEqual(verdict.sectorMatch.dropoffSector, "El Pozón & Nelson Mandela")
    }

    func testRejectsStrictModeOutsideAllowedSectors() {
        let lines = [
            "UberX",
            "$ 22.000",
            "3 min (1.0 km)",
            "Bocagrande",
            "14 min (5.0 km)",
            "La Plazuela, Cartagena"
        ]
        guard let offer = OfferParser.parse(lines: lines) else {
            return XCTFail("Expected offer to parse")
        }

        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: DriverEconomics(),
            zones: SectorZone.defaultCartagena,
            filterSettings: SectorFilterSettings(strictMode: true, checkPickup: true, checkDropoff: true)
        )

        XCTAssertEqual(verdict.decision, .reject)
        XCTAssertFalse(verdict.sectorMatch.passed)
    }

    func testRejectsMoneyLosingInDriveOfferAfterCommissionAndFuel() {
        let lines = [
            "inDrive · Ofrecer tarifa",
            "COP 7.000",
            "6 min (2.5 km)",
            "Crespo",
            "19 min (7.0 km)",
            "Bocagrande"
        ]
        guard let offer = OfferParser.parse(lines: lines) else {
            return XCTFail("Expected offer to parse")
        }

        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: DriverEconomics(costPerKm: 800, indriveCommissionPercent: 10),
            zones: SectorZone.defaultCartagena,
            filterSettings: SectorFilterSettings(strictMode: true)
        )

        XCTAssertEqual(verdict.decision, .reject)
        XCTAssertLessThan(verdict.netProfit, 0)
    }
}
