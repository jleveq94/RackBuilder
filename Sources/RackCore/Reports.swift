import Foundation

public struct BOMLine: Identifiable, Hashable, Sendable {
    public var id: UUID { gear.id }
    public var gear: GearItem
    public var quantity: Int
    public var unitPrice: Double? { gear.price }
    public var extendedPrice: Double? { gear.price.map { $0 * Double(quantity) } }
}

public struct CableTotal: Identifiable, Hashable, Sendable {
    public var id: String { type.rawValue }
    public var type: CableType
    public var count: Int
    public var totalFeet: Double
    public var unknownLengthCount: Int
}

public enum Reports {
    public static func billOfMaterials(_ project: Project) -> [BOMLine] {
        var counts: [UUID: Int] = [:]
        for p in project.allPlacements { counts[p.gearID, default: 0] += 1 }
        return project.gear.compactMap { g in
            guard let q = counts[g.id], q > 0 else { return nil }
            return BOMLine(gear: g, quantity: q)
        }
        .sorted {
            if $0.gear.category != $1.gear.category {
                return $0.gear.category.rawValue < $1.gear.category.rawValue
            }
            return $0.gear.displayName.localizedStandardCompare($1.gear.displayName) == .orderedAscending
        }
    }

    public static func cableTotals(_ project: Project) -> [CableTotal] {
        var map: [CableType: CableTotal] = [:]
        for c in project.cables {
            var t = map[c.type] ?? CableTotal(type: c.type, count: 0, totalFeet: 0, unknownLengthCount: 0)
            t.count += 1
            if let l = c.lengthFeet { t.totalFeet += l } else { t.unknownLengthCount += 1 }
            map[c.type] = t
        }
        return map.values.sorted { $0.type.rawValue < $1.type.rawValue }
    }

    public static func totalPrice(_ project: Project) -> Double {
        billOfMaterials(project).compactMap(\.extendedPrice).reduce(0, +)
    }
}

public enum CSV {
    public static func escape(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    public static func make(_ rows: [[String]]) -> String {
        rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    static func num(_ v: Double?, digits: Int = 1) -> String {
        guard let v else { return "" }
        return String(format: "%.\(digits)f", v)
    }

    public static func cableSchedule(_ project: Project) -> String {
        var rows = [["Label", "Type", "Color", "Length (ft)", "From", "To", "Notes"]]
        for c in project.cables {
            rows.append([c.label, c.type.rawValue, c.color.rawValue, num(c.lengthFeet),
                         project.describe(c.from), project.describe(c.to), c.notes])
        }
        return make(rows)
    }

    public static func billOfMaterials(_ project: Project) -> String {
        var rows = [["Qty", "Manufacturer", "Model", "Category", "Rack Units", "Unit Price", "Extended", "Product URL"]]
        for line in Reports.billOfMaterials(project) {
            rows.append([String(line.quantity), line.gear.manufacturer, line.gear.model,
                         line.gear.category.rawValue, String(line.gear.rackUnits),
                         num(line.unitPrice, digits: 2), num(line.extendedPrice, digits: 2),
                         line.gear.productURL])
        }
        rows.append(["", "", "", "", "", "Total", num(Reports.totalPrice(project), digits: 2), ""])
        rows.append([])
        rows.append(["Cable Type", "Count", "Total Feet", "Unknown Length"])
        for t in Reports.cableTotals(project) {
            rows.append([t.type.rawValue, String(t.count), num(t.totalFeet), String(t.unknownLengthCount)])
        }
        return make(rows)
    }

    public static func rackLayout(_ project: Project) -> String {
        var rows = [["Rack", "Location", "U (top)", "U (bottom)", "Position", "Mount", "Device", "Manufacturer", "Model",
                     "Circuit", "Watts", "Weight (lb)", "Notes"]]
        for rack in project.racks {
            let sorted = rack.placements.sorted {
                $0.bottomU != $1.bottomU ? $0.bottomU > $1.bottomU : $0.column < $1.column
            }
            for p in sorted {
                let g = project.gear(id: p.gearID)
                let top = p.bottomU + (g?.rackUnits ?? 1) - 1
                var position = "Full"
                if let w = g?.width, w != .full { position = "\(w.shortLabel) \(w.positionName(column: p.column))" }
                rows.append([rack.name, rack.location,
                             String(rack.displayNumber(forU: top)), String(rack.displayNumber(forU: p.bottomU)),
                             position,
                             p.face.rawValue, project.displayName(of: p), g?.manufacturer ?? "", g?.model ?? "",
                             p.circuit, num(g?.powerWatts, digits: 0), num(g?.weightLbs), p.notes])
            }
        }
        return make(rows)
    }

    public static func powerReport(_ project: Project) -> String {
        var rows = [["Rack", "Circuit", "Devices", "Watts", "Amps", "Breaker (A)", "Load %", "Status"]]
        for rack in project.racks {
            let s = PowerCalculator.summarize(rack: rack, project: project)
            for c in s.circuits {
                rows.append([rack.name, c.name, String(c.deviceCount), num(c.watts, digits: 0),
                             num(c.amps, digits: 2), num(c.breakerAmps, digits: 0),
                             num(c.fraction * 100, digits: 0), c.status.rawValue])
            }
            rows.append([rack.name, "TOTAL", String(rack.placements.count), num(s.totalWatts, digits: 0),
                         num(s.totalAmps, digits: 2), "", "", "BTU/hr \(num(s.btuPerHour, digits: 0))"])
            if !s.missingPower.isEmpty {
                rows.append([rack.name, "Missing power data", s.missingPower.joined(separator: "; ")])
            }
        }
        return make(rows)
    }
}
