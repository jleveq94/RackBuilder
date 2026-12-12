import Foundation

public enum PlacementIssue: Equatable, Sendable {
    case outOfBounds
    /// Another device is already mounted on the same rails in that space.
    case overlaps(UUID)
    /// A device on the opposite rails is too deep to share the space.
    case depthConflict(UUID)
}

/// A position in a rack: vertical (bottom U) and horizontal (column in sixths).
public struct RackSlot: Equatable, Hashable, Sendable {
    public var bottomU: Int
    public var column: Int
    public init(bottomU: Int, column: Int = 0) {
        self.bottomU = bottomU
        self.column = column
    }
}

public enum RackLayout {
    public static func range(bottomU: Int, units: Int) -> ClosedRange<Int> {
        bottomU...(bottomU + max(units, 1) - 1)
    }

    public static func columns(start: Int, width: RackWidth) -> Range<Int> {
        let s = width.snap(column: start)
        return s..<(s + width.columns)
    }

    /// Checks whether `gear` can be mounted at `bottomU`/`column` on `face` rails.
    ///
    /// - Half- and third-rack devices can share a rack space side by side.
    /// - Gear can sit inside the space of a shelf (`holdsGear`) on the same rails.
    /// - Front- and rear-mounted devices may share space only when both depths
    ///   are known and fit inside the rack's rail depth.
    public static func check(gear: GearItem, bottomU: Int, column: Int = 0, face: RackFace, in rack: Rack,
                             ignoring placementID: UUID? = nil,
                             lookup: (UUID) -> GearItem?) -> PlacementIssue? {
        let r = range(bottomU: bottomU, units: gear.rackUnits)
        if r.lowerBound < 1 || r.upperBound > rack.units { return .outOfBounds }
        let cols = columns(start: column, width: gear.width)
        for p in rack.placements where p.id != placementID {
            guard let other = lookup(p.gearID) else { continue }
            let otherRange = range(bottomU: p.bottomU, units: other.rackUnits)
            guard r.overlaps(otherRange) else { continue }

            // One is a shelf and the other fits completely inside it.
            if other.holdsGear != gear.holdsGear && p.face == face {
                let shelf = other.holdsGear ? otherRange : r
                let item = other.holdsGear ? r : otherRange
                if shelf.lowerBound <= item.lowerBound && item.upperBound <= shelf.upperBound { continue }
            }

            let otherCols = columns(start: p.column, width: other.width)
            guard cols.overlaps(otherCols) else { continue }
            if p.face == face { return .overlaps(p.id) }
            if let a = gear.depthInches, let b = other.depthInches, a + b <= rack.depthInches {
                continue
            }
            return .depthConflict(p.id)
        }
        return nil
    }

    /// Highest free position (racks are usually filled top-down), left to right.
    public static func firstFreeSlot(for gear: GearItem, face: RackFace, in rack: Rack,
                                     lookup: (UUID) -> GearItem?) -> RackSlot? {
        let top = rack.units - gear.rackUnits + 1
        guard top >= 1 else { return nil }
        for b in stride(from: top, through: 1, by: -1) {
            for col in gear.width.positions
            where check(gear: gear, bottomU: b, column: col, face: face, in: rack, lookup: lookup) == nil {
                return RackSlot(bottomU: b, column: col)
            }
        }
        return nil
    }

    /// Nearest valid position to a requested one (prefers the requested column,
    /// then others in the same space, then searches up/down), used for drops.
    public static func nearestFreeSlot(to requested: Int, column: Int = 0, for gear: GearItem,
                                       face: RackFace, in rack: Rack, ignoring placementID: UUID? = nil,
                                       maxDistance: Int = 2,
                                       lookup: (UUID) -> GearItem?) -> RackSlot? {
        let preferred = gear.width.snap(column: column)
        let cols = [preferred] + gear.width.positions.filter { $0 != preferred }
        for d in 0...maxDistance {
            for candidate in d == 0 ? [requested] : [requested + d, requested - d] {
                for col in cols where check(gear: gear, bottomU: candidate, column: col, face: face, in: rack,
                                            ignoring: placementID, lookup: lookup) == nil {
                    return RackSlot(bottomU: candidate, column: col)
                }
            }
        }
        return nil
    }

    // MARK: Shelves

    /// Devices sitting on a shelf: same rails, fully inside its height, and
    /// overlapping it horizontally.
    public static func riders(of shelf: Placement, in rack: Rack,
                              lookup: (UUID) -> GearItem?) -> [Placement] {
        guard let sg = lookup(shelf.gearID), sg.holdsGear else { return [] }
        let shelfRange = range(bottomU: shelf.bottomU, units: sg.rackUnits)
        let shelfCols = columns(start: shelf.column, width: sg.width)
        return rack.placements.filter { p in
            guard p.id != shelf.id, p.face == shelf.face, let g = lookup(p.gearID), !g.holdsGear else { return false }
            let r = range(bottomU: p.bottomU, units: g.rackUnits)
            return shelfRange.lowerBound <= r.lowerBound && r.upperBound <= shelfRange.upperBound
                && columns(start: p.column, width: g.width).overlaps(shelfCols)
        }
    }

    /// Finds the nearest position (bottom U) where a shelf and everything on it
    /// can move together, keeping the gear in the same spots on the shelf.
    public static func nearestGroupSlot(shelf: Placement, riders: [Placement], to requested: Int,
                                        face: RackFace, in rack: Rack, maxDistance: Int = 2,
                                        lookup: (UUID) -> GearItem?) -> Int? {
        guard let shelfGear = lookup(shelf.gearID) else { return nil }
        let groupIDs = Set(riders.map(\.id)).union([shelf.id])
        var base = rack
        base.placements.removeAll { groupIDs.contains($0.id) }

        for d in 0...maxDistance {
            for candidate in d == 0 ? [requested] : [requested + d, requested - d] {
                guard check(gear: shelfGear, bottomU: candidate, column: shelf.column, face: face,
                            in: base, lookup: lookup) == nil else { continue }
                var trial = base
                var movedShelf = shelf
                movedShelf.bottomU = candidate
                movedShelf.face = face
                trial.placements.append(movedShelf)
                let delta = candidate - shelf.bottomU
                var fits = true
                for rider in riders {
                    guard let g = lookup(rider.gearID) else { continue }
                    var m = rider
                    m.bottomU += delta
                    m.face = face
                    if check(gear: g, bottomU: m.bottomU, column: m.column, face: face, in: trial,
                             lookup: lookup) != nil {
                        fits = false
                        break
                    }
                    trial.placements.append(m)
                }
                if fits { return candidate }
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
