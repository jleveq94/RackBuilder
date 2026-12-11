import SwiftUI
import RackCore

struct PowerView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let project = state.project
        let summaries = project.racks.map { RackPower(rack: $0, s: PowerCalculator.summarize(rack: $0, project: project)) }
        let totalW = summaries.map { $0.s.totalWatts }.reduce(0, +)
        let totalBTU = summaries.map { $0.s.btuPerHour }.reduce(0, +)
        let totalLbs = summaries.map { $0.s.weightLbs }.reduce(0, +)

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 28) {
                    Stat(title: "Total draw", value: Fmt.num(totalW, suffix: " W"))
                    Stat(title: "Heat load", value: Fmt.num(totalBTU, suffix: " BTU/hr"))
                    Stat(title: "Cooling", value: Fmt.num(totalBTU / 12000, digits: 2, suffix: " tons"))
                    Stat(title: "Weight", value: Fmt.num(totalLbs, suffix: " lb"))
                }
                Text("Each named circuit on a rack is treated as its own breaker. Assign circuits per device in the inspector (e.g. A, B, UPS). Loads above 80% of the breaker are flagged per the continuous-load guideline.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(summaries) { item in
                    let rack = item.rack
                    let s = item.s
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 28) {
                                Stat(title: "Draw", value: Fmt.num(s.totalWatts, suffix: " W"))
                                Stat(title: "Current", value: Fmt.num(s.totalAmps, digits: 1, suffix: " A @ \(Fmt.num(rack.voltage)) V"))
                                Stat(title: "Heat", value: Fmt.num(s.btuPerHour, suffix: " BTU/hr"))
                                Stat(title: "Weight", value: Fmt.num(s.weightLbs, suffix: " lb"))
                                Stat(title: "Space", value: "\(s.usedUnits)/\(s.totalUnits)U")
                            }
                            PowerMeter(summary: s)
                        }
                        .padding(6)
                    } label: {
                        HStack {
                            Text(rack.name).font(.headline)
                            if !rack.location.isEmpty { Text(rack.location).foregroundStyle(.secondary) }
                            Spacer()
                            Text(s.status.rawValue)
                                .font(.caption.bold())
                                .foregroundStyle(s.status == .ok ? Color.green : (s.status == .warning ? Color.orange : Color.red))
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Export Power Report (CSV)…") {
                        Exporter.saveText(CSV.powerReport(project), name: "\(project.name) Power.csv")
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
        }
    }
}

private struct RackPower: Identifiable {
    var rack: Rack
    var s: PowerSummary
    var id: UUID { rack.id }
}

struct Stat: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit()).fontWeight(.semibold)
        }
    }
}

struct BOMView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let project = state.project
        let lines = Reports.billOfMaterials(project)
        VStack(spacing: 0) {
            Table(lines) {
                TableColumn("Qty") { l in Text("\(l.quantity)").monospacedDigit() }
                    .width(min: 30, ideal: 40, max: 50)
                TableColumn("Manufacturer") { l in Text(l.gear.manufacturer) }
                TableColumn("Model") { l in Text(l.gear.model) }
                TableColumn("Category") { l in Text(l.gear.category.rawValue) }
                TableColumn("RU") { l in Text("\(l.gear.rackUnits)U") }
                    .width(min: 30, ideal: 40, max: 50)
                TableColumn("Unit Price") { l in Text(Fmt.money(l.unitPrice)).monospacedDigit() }
                TableColumn("Extended") { l in Text(Fmt.money(l.extendedPrice)).monospacedDigit() }
                TableColumn("Link") { l in
                    if let url = URL(string: l.gear.productURL), !l.gear.productURL.isEmpty {
                        Link("Product page", destination: url)
                    }
                }
            }
            .overlay {
                if lines.isEmpty {
                    ContentUnavailableView("Nothing Racked Yet", systemImage: "list.bullet.rectangle",
                                           description: Text("Gear you place in racks shows up here with quantities and prices."))
                }
            }
            HStack {
                CableTotalsBar(project: project)
                Spacer()
                Text("Gear total: \(Fmt.money(Reports.totalPrice(project)))")
                    .font(.headline.monospacedDigit())
                Button("Export CSV…") {
                    Exporter.saveText(CSV.billOfMaterials(project), name: "\(project.name) BOM.csv")
                }
                .padding(.trailing, 10)
            }
            .background(.bar)
        }
    }
}
