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

    func testLoadsAll210BarriosAndMatchesTargetDestination() {
        let catalog = BarrioCatalog.shared
        XCTAssertEqual(catalog.barrios.count, 210)

        let manga = catalog.matchBarrio(in: "Calle Real, Manga, Cartagena")
        let bocagrande = catalog.matchBarrio(in: "Av San Martin, Bocagrande")
        let olaya = catalog.matchBarrio(in: "Olaya Herrera sector central")

        XCTAssertNotNil(manga)
        XCTAssertNotNil(bocagrande)
        XCTAssertNotNil(olaya)

        let targetConfig = TargetDestinationConfig(
            targetBarrioId: manga?.id,
            targetRadiusKm: 2.0,
            allowOnTheWay: true,
            blockedBarrioIds: [olaya?.id].compactMap { $0 },
            currentLat: bocagrande?.lat,
            currentLng: bocagrande?.lng,
            currentBarrioId: bocagrande?.id
        )

        // Oferta rentable hacia Manga -> ACEPTA
        let goodOffer = OfferParser.parse(lines: [
            "UberX",
            "$ 16.500",
            "4 min (1.0 km)",
            "Av San Martin, Bocagrande",
            "11 min (3.8 km)",
            "Calle Real, Manga"
        ])!
        let goodVerdict = ProfitCalculator.evaluate(
            offer: goodOffer,
            economics: DriverEconomics(),
            zones: [],
            filterSettings: SectorFilterSettings(),
            targetConfig: targetConfig,
            catalog: catalog
        )
        XCTAssertEqual(goodVerdict.decision, .accept)

        // Oferta hacia Olaya (vetado / fuera de destino) -> RECHAZA
        let badOffer = OfferParser.parse(lines: [
            "DiDi Express",
            "$ 26.000",
            "4 min (1.0 km)",
            "Bocagrande",
            "20 min (9.0 km)",
            "Olaya Herrera, Calle Colombia"
        ])!
        let badVerdict = ProfitCalculator.evaluate(
            offer: badOffer,
            economics: DriverEconomics(),
            zones: [],
            filterSettings: SectorFilterSettings(),
            targetConfig: targetConfig,
            catalog: catalog
        )
        XCTAssertEqual(badVerdict.decision, .reject)
        XCTAssertFalse(badVerdict.sectorMatch.passed)
    }

    func testIgnoresOwnNotificationsAndNonOfferScreens() {
        // Notificación propia de RutaRentable (no debe generar bucle)
        let ownNotification = [
            "RutaRentable",
            "🔴 RECHAZA · Uber · $356.067 netos",
            "$13.202/km · $316.843/h",
            "Recogida muy lejos (14.1 km)"
        ]
        XCTAssertNil(OfferParser.parse(lines: ownNotification))

        // Pantalla cualquiera con dinero y km pero sin señal de oferta real
        let randomScreen = [
            "Saldo actual",
            "$ 380.000",
            "14.1 km recorridos hoy",
            "45 min conectado"
        ]
        XCTAssertNil(OfferParser.parse(lines: randomScreen))

        // Tarjeta real de Uber Driver Colombia con comas decimales
        let realUberColombia = [
            "Exclusivo · UberX",
            "COP 14.500",
            "4 min (1,2 km) de distancia",
            "Av San Martin, Bocagrande",
            "Viaje de 12 min (4,1 km)",
            "Calle Real, Manga",
            "Aceptar"
        ]
        let parsed = OfferParser.parse(lines: realUberColombia)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.grossFare, 14500)
        XCTAssertEqual(parsed?.pickupKm ?? 0, 1.2, accuracy: 0.05)
        XCTAssertEqual(parsed?.tripKm ?? 0, 4.1, accuracy: 0.05)
    }

    func testParsesExactRealUberMotoCartagenaCard() {
        let exactRealCard = [
            "Moto",
            "$ 8.585",
            "$885/km est.",
            "4,95 (244)",
            "Verificado",
            "+$ 400 incluido",
            "4 min (1.2 km)",
            "Variante Mamonal Gambote, Zona",
            "Industrial",
            "22 min (8.5 km)",
            "Dg. 62, Tacarigua",
            "Me interesa"
        ]

        guard let offer = OfferParser.parse(lines: exactRealCard) else {
            return XCTFail("Debe reconocer la tarjeta real de Uber Moto Cartagena")
        }

        XCTAssertEqual(offer.platform, .uber)
        XCTAssertEqual(offer.grossFare, 8585)
        XCTAssertEqual(offer.pickupKm, 1.2, accuracy: 0.01)
        XCTAssertEqual(offer.tripKm, 8.5, accuracy: 0.01)
        XCTAssertEqual(offer.pickupMinutes, 4, accuracy: 0.1)
        XCTAssertEqual(offer.tripMinutes, 22, accuracy: 0.1)

        let catalog = BarrioCatalog.shared
        let pickup = catalog.matchBarrio(in: offer.pickupAddress)
        let dropoff = catalog.matchBarrio(in: offer.dropoffAddress)
        XCTAssertEqual(pickup?.id, "mamonal")
        XCTAssertEqual(dropoff?.id, "tacarigua")

        let motoEconomics = DriverEconomics(
            costPerKm: 250,
            indriveCommissionPercent: 10,
            minNetPerKm: 900,
            minNetPerHour: 18000,
            minGrossFare: 4500,
            maxPickupKm: 2.5
        )
        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: motoEconomics,
            zones: [],
            filterSettings: SectorFilterSettings(),
            targetConfig: TargetDestinationConfig(targetBarrioId: "tacarigua", targetRadiusKm: 2.0),
            catalog: catalog
        )
        // Aunque va a Tacarigua, paga solo $885/km bruto ($635/km neto) -> debe RECHAZAR por baja rentabilidad.
        XCTAssertEqual(verdict.decision, .reject)
        XCTAssertTrue(verdict.sectorMatch.passed)
        XCTAssertEqual(verdict.sectorMatch.dropoffSector, "Tacarigua")
    }
}
