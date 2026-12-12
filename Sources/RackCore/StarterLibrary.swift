import Foundation

/// Generic, brand-neutral items so a new library is useful immediately.
/// Real products get added through the web importer.
public enum StarterLibrary {
    public static var items: [GearItem] {
        func iec() -> GearPort { GearPort(name: "AC Inlet", kind: .iec, direction: .input, face: .rear) }

        return [
            GearItem(manufacturer: "Generic", model: "1U Blank Panel", category: .accessory, rackUnits: 1,
                     depthInches: 0.5, weightLbs: 1, price: 12),
            GearItem(manufacturer: "Generic", model: "2U Blank Panel", category: .accessory, rackUnits: 2,
                     depthInches: 0.5, weightLbs: 2, price: 18),
            GearItem(manufacturer: "Generic", model: "1U Vent Panel", category: .accessory, rackUnits: 1,
                     depthInches: 0.5, weightLbs: 1, price: 15, tintHex: "#1B1B1B"),
            GearItem(manufacturer: "Generic", model: "1U Brush Pass-Through", category: .accessory, rackUnits: 1,
                     depthInches: 1, weightLbs: 1, price: 25),
            GearItem(manufacturer: "Generic", model: "1U Vented Shelf", category: .accessory, rackUnits: 1,
                     depthInches: 14, weightLbs: 4, price: 45, notes: "Half- and third-rack gear can sit on it.", holdsGear: true),
            GearItem(manufacturer: "Generic", model: "2U Vented Shelf", category: .accessory, rackUnits: 2,
                     depthInches: 16, weightLbs: 6, price: 60, holdsGear: true),
            GearItem(manufacturer: "Generic", model: "2U Locking Drawer", category: .accessory, rackUnits: 2,
                     depthInches: 15, weightLbs: 12, price: 110, notes: "Spare batteries, adapters, gaff tape."),
            GearItem(manufacturer: "Generic", model: "1U Rear Lacing Bar", category: .accessory, rackUnits: 1,
                     depthInches: 2, weightLbs: 0.5, price: 10),
            GearItem(manufacturer: "Generic", model: "1U Power Conditioner (8 Outlet)", category: .power, rackUnits: 1,
                     depthInches: 10, weightLbs: 8, powerWatts: 0, price: 150,
                     notes: "Set the circuit's breaker rating on the rack. Outlets are rear.",
                     ports: [GearPort(name: "AC Inlet (cord)", kind: .nema, direction: .input, face: .rear)] +
                        GearPort.series(base: "Outlet", count: 8, kind: .nema, direction: .output, face: .rear) +
                        [GearPort(name: "Front Outlet", kind: .nema, direction: .output, face: .front)]),
            GearItem(manufacturer: "Generic", model: "1U Rear-Mount PDU (8 Outlet)", category: .power, rackUnits: 1,
                     depthInches: 2, weightLbs: 4, powerWatts: 0, price: 90,
                     ports: [GearPort(name: "AC Inlet (cord)", kind: .nema, direction: .input, face: .rear)] +
                        GearPort.series(base: "Outlet", count: 8, kind: .nema, direction: .output, face: .rear)),
            GearItem(manufacturer: "Generic", model: "24-Port Cat6 Patch Panel", category: .patch, rackUnits: 1,
                     depthInches: 4, weightLbs: 2, price: 60,
                     ports: GearPort.series(base: "Front", count: 24, kind: .rj45, direction: .bidirectional, face: .front) +
                        GearPort.series(base: "Rear", count: 24, kind: .rj45, direction: .bidirectional, face: .rear)),
            GearItem(manufacturer: "Generic", model: "16-Ch XLR Patch Panel", category: .patch, rackUnits: 1,
                     depthInches: 3, weightLbs: 3, price: 120,
                     ports: GearPort.series(base: "Front", count: 16, kind: .xlr, direction: .bidirectional, face: .front) +
                        GearPort.series(base: "Rear", count: 16, kind: .xlr, direction: .bidirectional, face: .rear)),
            GearItem(manufacturer: "Generic", model: "16-Port Gigabit PoE Switch", category: .networking, rackUnits: 1,
                     depthInches: 10, weightLbs: 6, powerWatts: 200, price: 350,
                     notes: "Placeholder — replace with your actual switch (dedicated VLAN/QoS for Dante recommended).",
                     ports: GearPort.series(base: "Port", count: 16, kind: .rj45, direction: .bidirectional, face: .front) +
                        [iec()]),
            GearItem(manufacturer: "Apple", model: "Mac mini", category: .computer, rackUnits: 2,
                     depthInches: 8, weightLbs: 3, powerWatts: 65, price: 700,
                     notes: "ProPresenter / playback / streaming machine. Third-rack: set it on a 2U shelf.",
                     ports: [GearPort(name: "HDMI Out", kind: .hdmi, direction: .output, face: .rear),
                             GearPort(name: "Ethernet", kind: .rj45, direction: .bidirectional, face: .rear),
                             GearPort(name: "USB-C / Thunderbolt", kind: .usb, direction: .bidirectional, face: .rear),
                             iec()],
                     width: .third),
            GearItem(manufacturer: "Generic", model: "2U UPS (1500VA)", category: .power, rackUnits: 2,
                     depthInches: 18, weightLbs: 35, powerWatts: 30, price: 500,
                     notes: "Watts listed is self-consumption. Keep console, network and stage boxes on UPS.",
                     ports: [GearPort(name: "AC Inlet", kind: .nema, direction: .input, face: .rear)] +
                        GearPort.series(base: "Battery Outlet", count: 6, kind: .nema, direction: .output, face: .rear)),
        ]
    }
}
