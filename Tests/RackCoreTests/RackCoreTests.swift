import XCTest
@testable import RackCore

final class RackLayoutTests: XCTestCase {
    func makeProject() -> (Project, GearItem, GearItem) {
        let mixer = GearItem(manufacturer: "Acme", model: "Mixer", category: .audioMixer, rackUnits: 3,
                             depthInches: 12, powerWatts: 240)
        let pdu = GearItem(manufacturer: "Acme", model: "PDU", category: .power, rackUnits: 1,
                           depthInches: 2, powerWatts: 0)
        var project = Project(racks: [Rack(name: "R1", units: 10, depthInches: 20)], gear: [mixer, pdu])
        project.racks[0].placements = [Placement(gearID: mixer.id, bottomU: 5)]
        return (project, mixer, pdu)
    }

    func testOverlapAndBounds() {
        let (project, mixer, _) = makeProject()
        let rack = project.racks[0]
        let lookup: (UUID) -> GearItem? = { project.gear(id: $0) }
        XCTAssertEqual(RackLayout.check(gear: mixer, bottomU: 9, face: .front, in: rack, lookup: lookup), .outOfBounds)
        XCTAssertEqual(RackLayout.check(gear: mixer, bottomU: 0, face: .front, in: rack, lookup: lookup), .outOfBounds)
        XCTAssertEqual(RackLayout.check(gear: mixer, bottomU: 6, face: .front, in: rack, lookup: lookup),
                       .overlaps(rack.placements[0].id))
        XCTAssertNil(RackLayout.check(gear: mixer, bottomU: 8, face: .front, in: rack, lookup: lookup))
        XCTAssertNil(RackLayout.check(gear: mixer, bottomU: 2, face: .front, in: rack, lookup: lookup))
    }

    func testRearMountSharesSpaceWhenShallow() {
        let (project, _, pdu) = makeProject()
        let rack = project.racks[0]
        let lookup: (UUID) -> GearItem? = { project.gear(id: $0) }
        // 12" mixer + 2" PDU fits in 20" rack.
        XCTAssertNil(RackLayout.check(gear: pdu, bottomU: 6, face: .rear, in: rack, lookup: lookup))
        var deep = pdu
        deep.depthInches = 10
        XCTAssertEqual(RackLayout.check(gear: deep, bottomU: 6, face: .rear, in: rack, lookup: { id in
            id == deep.id ? deep : project.gear(id: id)
        }), .depthConflict(rack.placements[0].id))
    }

    func testFirstFreeSlotFillsTopDown() {
        let (project, _, pdu) = makeProject()
        let lookup: (UUID) -> GearItem? = { project.gear(id: $0) }
        XCTAssertEqual(RackLayout.firstFreeSlot(for: pdu, face: .front, in: project.racks[0], lookup: lookup), 10)
        XCTAssertEqual(RackLayout.usedUnits(in: project.racks[0], lookup: lookup), 3)
        XCTAssertEqual(RackLayout.emptySpans(in: project.racks[0], lookup: lookup), [8...10, 1...4])
    }
}

final class PowerTests: XCTestCase {
    func testCircuitStatus() {
        let amp = GearItem(model: "Amp", category: .amplifier, rackUnits: 2, weightLbs: 30, powerWatts: 1000)
        let blank = GearItem(model: "Blank", category: .accessory, rackUnits: 1)
        var project = Project(racks: [Rack(units: 12, voltage: 120, breakerAmps: 20)], gear: [amp, blank])
        project.racks[0].placements = [
            Placement(gearID: amp.id, bottomU: 1, circuit: "A"),
            Placement(gearID: amp.id, bottomU: 3, circuit: "A"),
            Placement(gearID: blank.id, bottomU: 5),
        ]
        let s = PowerCalculator.summarize(rack: project.racks[0], project: project)
        XCTAssertEqual(s.totalWatts, 2000)
        XCTAssertEqual(s.totalAmps, 2000.0 / 120.0, accuracy: 0.001)
        XCTAssertEqual(s.circuits.first?.status, .warning) // 16.7 A > 16 A continuous
        XCTAssertTrue(s.missingPower.isEmpty, "Passive gear shouldn't be flagged")
        XCTAssertEqual(s.weightLbs, 60)
        XCTAssertEqual(s.usedUnits, 5)
    }
}

final class ReportTests: XCTestCase {
    func testCSVEscaping() {
        XCTAssertEqual(CSV.escape("plain"), "plain")
        XCTAssertEqual(CSV.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSV.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
    }

    func testCableLabelsAndRemoval() {
        let g = GearItem(model: "Box", ports: [GearPort(name: "In 1")])
        var project = Project(racks: [Rack(units: 4)], gear: [g])
        let p = Placement(gearID: g.id, bottomU: 1)
        project.racks[0].placements = [p]
        let label = project.makeCableLabel()
        XCTAssertEqual(label, "C-001")
        project.cables = [Cable(label: label, from: CableEnd(placementID: p.id, portID: g.ports[0].id),
                                to: .external("Stage Pocket 1"))]
        XCTAssertEqual(project.describe(project.cables[0].from), "Rack › Box › In 1")
        project.removePlacement(id: p.id)
        XCTAssertTrue(project.cables.isEmpty)
        XCTAssertTrue(project.gear.isEmpty)
    }

    func testProjectRoundTripAndForwardCompat() throws {
        let project = Project.newDefault()
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertEqual(decoded, project)
        // Old/minimal files still load.
        let minimal = #"{"name":"Old","racks":[{"name":"R"}]}"#.data(using: .utf8)!
        let old = try JSONDecoder().decode(Project.self, from: minimal)
        XCTAssertEqual(old.racks.first?.units, 12)
    }
}

final class ParserTests: XCTestCase {
    func testParsesJSONLDProduct() {
        let ld = """
        {"@context":"https://schema.org","@type":"Product","name":"Allen & Heath DX168 Dante Expander",
         "brand":{"@type":"Brand","name":"Allen & Heath"},"mpn":"AH-DX168",
         "image":["/images/images500x500/allen_heath_dx168.jpg"],
         "offers":{"@type":"Offer","price":"2899.00"}}
        """
        let page = PageScrape(
            url: "https://www.bhphotovideo.com/c/product/123/dx168.html",
            title: "Allen & Heath DX168 | B&H Photo Video",
            text: "Specs\nRack Units 2 RU\nPower Consumption: 60 W\nWeight 15.4 lb\nDepth 10.5\"",
            jsonld: [ld])
        let s = ProductPageParser.suggest(from: page)
        XCTAssertEqual(s.manufacturer, "Allen & Heath")
        XCTAssertEqual(s.model, "DX168 Dante Expander")
        XCTAssertEqual(s.rackUnits, 2)
        XCTAssertEqual(s.powerWatts, 60)
        XCTAssertEqual(s.weightLbs, 15.4)
        XCTAssertEqual(s.depthInches, 10.5)
        XCTAssertEqual(s.price, 2899)
        XCTAssertEqual(s.category, .stageBox)
        XCTAssertEqual(s.images.first?.url,
                       "https://www.bhphotovideo.com/images/images2500x2500/allen_heath_dx168.jpg")
        XCTAssertEqual(s.images.first?.fallbackURL,
                       "https://www.bhphotovideo.com/images/images500x500/allen_heath_dx168.jpg")
    }

    func testFallbackHeuristics() {
        let page = PageScrape(url: "https://example.com/p", title: "Furman PL-8C 1U Power Conditioner - Sweetwater",
                              meta: ["og:image": "https://example.com/furman.jpg"],
                              text: "Dimensions: 19 x 1.75 x 254 mm")
        let s = ProductPageParser.suggest(from: page)
        XCTAssertEqual(s.manufacturer, "Furman")
        XCTAssertEqual(s.rackUnits, 1)
        XCTAssertEqual(s.category, .power)
        XCTAssertEqual(s.depthInches, 10)
        XCTAssertEqual(s.images.first?.url, "https://example.com/furman.jpg")
    }

    func testSearchURLEncodesAmpersand() {
        let url = SearchSite.bh.searchURL(for: "Allen & Heath DX168")
        XCTAssertEqual(url?.absoluteString, "https://www.bhphotovideo.com/c/search?q=Allen%20%26%20Heath%20DX168")
    }
}
