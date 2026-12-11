import Foundation

public enum LoadStatus: String, Sendable {
    case ok = "OK"
    /// Above 80% of the breaker — the NEC continuous-load guideline.
    case warning = "Over 80% continuous"
    case over = "Over breaker rating"
}

public struct CircuitLoad: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var watts: Double
    public var amps: Double
    public var deviceCount: Int
    public var breakerAmps: Double

    public var continuousLimitAmps: Double { breakerAmps * 0.8 }
    public var fraction: Double { breakerAmps > 0 ? amps / breakerAmps : 0 }
    public var status: LoadStatus {
        if amps > breakerAmps { return .over }
        if amps > continuousLimitAmps { return .warning }
        return .ok
    }
}

public struct PowerSummary: Sendable {
    public var totalWatts: Double = 0
    public var totalAmps: Double = 0
    public var btuPerHour: Double = 0
    public var weightLbs: Double = 0
    public var usedUnits: Int = 0
    public var totalUnits: Int = 0
    public var voltage: Double = 120
    public var breakerAmps: Double = 20
    public var circuits: [CircuitLoad] = []
    /// Devices with no power figure entered (totals are understated).
    public var missingPower: [String] = []
    public var missingWeight: [String] = []
    public var totalPrice: Double = 0

    public var freeUnits: Int { max(0, totalUnits - usedUnits) }

    public var status: LoadStatus {
        if circuits.contains(where: { $0.status == .over }) { return .over }
        if circuits.contains(where: { $0.status == .warning }) { return .warning }
        return .ok
    }
}

public enum PowerCalculator {
    public static func summarize(rack: Rack, project: Project, library: [GearItem] = []) -> PowerSummary {
        let lookup: (UUID) -> GearItem? = { id in project.gear(id: id) ?? library.first { $0.id == id } }
        var s = PowerSummary()
        s.voltage = rack.voltage
        s.breakerAmps = rack.breakerAmps
        s.totalUnits = rack.units
        s.usedUnits = RackLayout.usedUnits(in: rack, lookup: lookup)

        var byCircuit: [String: (watts: Double, count: Int)] = [:]
        for p in rack.placements {
            guard let gear = lookup(p.gearID) else { continue }
            let name = project.displayName(of: p)
            if let w = gear.powerWatts {
                s.totalWatts += w
                let key = p.circuit.trimmingCharacters(in: .whitespaces).isEmpty
                    ? "Unassigned" : p.circuit.trimmingCharacters(in: .whitespaces)
                var entry = byCircuit[key] ?? (0, 0)
                entry.watts += w
                entry.count += 1
                byCircuit[key] = entry
            } else if !isPassive(gear) {
                s.missingPower.append(name)
            }
            if let btu = gear.effectiveBTU { s.btuPerHour += btu }
            if let lbs = gear.weightLbs { s.weightLbs += lbs } else { s.missingWeight.append(name) }
            if let price = gear.price { s.totalPrice += price }
        }
        let v = rack.voltage > 0 ? rack.voltage : 120
        s.totalAmps = s.totalWatts / v
        s.circuits = byCircuit
            .map { CircuitLoad(name: $0.key, watts: $0.value.watts, amps: $0.value.watts / v,
                               deviceCount: $0.value.count, breakerAmps: rack.breakerAmps) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return s
    }

    /// Blank panels, shelves, patch panels etc. don't draw power.
    public static func isPassive(_ gear: GearItem) -> Bool {
        gear.category == .accessory || gear.category == .patch
    }
}
