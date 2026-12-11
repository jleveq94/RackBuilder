import Foundation

public enum PlacementIssue: Equatable, Sendable {
    case outOfBounds
    /// Another device is already mounted on the same rails in that space.
    case overlaps(UUID)
    /// A device on the opposite rails is too deep to share the space.
    case depthConflict(UUID)
}

public enum RackLayout {
    public static func range(bottomU: Int, units: Int) -> ClosedRange<Int> {
        bottomU...(bottomU + max(units, 1) - 1)
    }

    /// Checks whether `gear` can be mounted at `bottomU` on `face` rails.
    ///
    /// Front- and rear-mounted devices may share the same U only when both
    /// depths are known and fit inside the rack's rail depth (e.g. a shallow
    /// rear PDU behind a shallow front panel).
    public static func check(gear: GearItem, bottomU: Int, face: RackFace, in rack: Rack,
                             ignoring placementID: UUID? = nil,
                             lookup: (UUID) -> GearItem?) -> PlacementIssue? {
        let r = range(bottomU: bottomU, units: gear.rackUnits)
        if r.lowerBound < 1 || r.upperBound > rack.units { return .outOfBounds }
        for p in rack.placements where p.id != placementID {
            guard let other = lookup(p.gearID) else { continue }
            let otherRange = range(bottomU: p.bottomU, units: other.rackUnits)
            guard r.overlaps(otherRange) else { continue }
            if p.face == face { return .overlaps(p.id) }
            if let a = gear.depthInches, let b = other.depthInches, a + b <= rack.depthInches {
                continue
            }
            return .depthConflict(p.id)
        }
        return nil
    }

    /// Highest free position (racks are usually filled top-down).
    public static func firstFreeSlot(for gear: GearItem, face: RackFace, in rack: Rack,
                                     lookup: (UUID) -> GearItem?) -> Int? {
        let top = rack.units - gear.rackUnits + 1
        guard top >= 1 else { return nil }
        for b in stride(from: top, through: 1, by: -1) {
            if check(gear: gear, bottomU: b, face: face, in: rack, lookup: lookup) == nil { return b }
        }
        return nil
    }

    /// Nearest valid position to a requested one (searches outward), used when
    /// a drop lands slightly off.
    public static func nearestFreeSlot(to requested: Int, for gear: GearItem, face: RackFace,
                                       in rack: Rack, ignoring placementID: UUID? = nil,
                                       maxDistance: Int = 2,
                                       lookup: (UUID) -> GearItem?) -> Int? {
        for d in 0...maxDistance {
            for candidate in d == 0 ? [requested] : [requested + d, requested - d] {
                if check(gear: gear, bottomU: candidate, face: face, in: rack,
                         ignoring: placementID, lookup: lookup) == nil {
                    return candidate
                }
            }
        }
        return nil
    }

    /// Number of distinct rack units with anything mounted in them.
    public static func usedUnits(in rack: Rack, lookup: (UUID) -> GearItem?) -> Int {
        var used = Set<Int>()
        for p in rack.placements {
            let ru = lookup(p.gearID)?.rackUnits ?? 1
            for u in range(bottomU: p.bottomU, units: ru) where u >= 1 && u <= rack.units {
                used.insert(u)
            }
        }
        return used.count
    }

    /// Contiguous empty spans, top-down, e.g. for "fill with blanks".
    public static func emptySpans(in rack: Rack, lookup: (UUID) -> GearItem?) -> [ClosedRange<Int>] {
        var used = Set<Int>()
        for p in rack.placements {
            let ru = lookup(p.gearID)?.rackUnits ?? 1
            for u in range(bottomU: p.bottomU, units: ru) { used.insert(u) }
        }
        var spans: [ClosedRange<Int>] = []
        var start: Int? = nil
        for u in stride(from: rack.units, through: 1, by: -1) {
            if used.contains(u) {
                if let s = start { spans.append((u + 1)...s); start = nil }
            } else if start == nil {
                start = u
            }
        }
        if let s = start { spans.append(1...s) }
        return spans
    }

    public static func describe(_ issue: PlacementIssue, project: Project) -> String {
        switch issue {
        case .outOfBounds:
            return "That doesn't fit inside the rack."
        case .overlaps(let id):
            let name = project.placement(id: id).map { project.displayName(of: $0) } ?? "another device"
            return "That space is taken by \(name)."
        case .depthConflict(let id):
            let name = project.placement(id: id).map { project.displayName(of: $0) } ?? "another device"
            return "Not enough depth: \(name) is mounted on the other rails there. (Set gear depths to allow sharing.)"
        }
    }
}
