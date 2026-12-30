import ComposableArchitecture
import SwiftUI

struct TravelCardView: View {
    @State private var run = ToolRun()
    @State private var card: TravelCard?
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(title: "Travel card balance", purpose: "Shows what is left on a travel card and where it was last used. Nothing on the card is changed, and nothing leaves your iPhone.", run: run) {
            if let card {
                VStack(alignment: .leading, spacing: 8) {
                    Text(card.name).font(.title2.weight(.bold))
                    if let balance = card.balance { HeroText(balance) }
                    Text(card.place).font(.title3)
                }
                .foregroundStyle(.white)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
                .background(Theme.focus, in: .rect(cornerRadius: Theme.cornerRadius))
                .comesIntoFocus()
                .accessibilityElement(children: .combine)
                if card.balance == nil { Text("This card keeps its balance to itself.").font(.title3) }
                if !card.trips.isEmpty {
                    Text("Last used").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    ForEach(card.trips) { trip in
                        ViewThatFits(in: .horizontal) {
                            HStack { words(trip); Spacer(minLength: 12); Text(trip.amount ?? "").font(.title3.weight(.semibold).monospacedDigit()) }
                            VStack(alignment: .leading) { words(trip); Text(trip.amount ?? "").font(.title3.weight(.semibold)) }
                        }
                        .accessibilityElement(children: .combine)
                        Divider()
                    }
                }
            }
            ScanButton(title: card == nil ? "Scan a card" : "Scan another", run: run) {
                card = nil
                run {
                    card = try await nfc.use("Hold the top of your iPhone on the card.") { try await TravelCard.read($0) }
                    return card.map { "\($0.name) read." }
                }
            }
            if card == nil {
                Fact("Works with", "Suica, PASMO, ICOCA and other Japanese cards, Edy, nanaco, WAON, Octopus, T-money, Cashbee, China T-Union, Shenzhen Tong, Wuhan Tong, EZ-Link, NETS FlashPay, Opal, Clipper, ORCA, HSL and Waltti")
                Text("Myki, Hop Fastpass, Leap and Calypso cards such as Navigo are recognised, but keep their balance private. Apple doesn’t let any iPhone app read bank cards.").font(.body)
            }
        }
    }

    private func words(_ trip: TravelCard.Trip) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(trip.title).font(.title3.weight(.semibold))
            if let date = trip.date { Text(date.formatted(date: .abbreviated, time: trip.hasTime ? .shortened : .omitted)).font(.body) }
        }
    }
}

extension SharedKey where Self == FileStorageKey<[Figure]>.Default {
    static var figures: Self { Self[.fileStorage(.applicationSupportDirectory.appending(path: "Figures.json")), default: []] }
}

struct FigureView: View {
    @State private var run = ToolRun()
    @State private var figure: Figure?
    @Shared(.figures) private var collection
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(title: "Amiibo", purpose: "Finds out which figure or card it is. The name and picture come from AmiiboAPI, a list kept by fans. Only the figure’s number is sent.", run: run) {
            if let figure {
                portrait(figure, height: 220)
                Text(figure.name).font(.largeTitle.weight(.heavy))
                if !figure.series.isEmpty { Fact("Series", figure.series) }
                if !figure.game.isEmpty { Fact("Game", figure.game) }
                Fact("Number", figure.id)
                if !collection.contains(where: { $0.id == figure.id }) {
                    Button("Add to my collection", systemImage: "plus") { $collection.withLock { $0.append(figure) } }.buttonStyle(.big(.outlined))
                }
            }
            ScanButton(title: "Scan a figure", run: run) {
                figure = nil
                run {
                    let found = try await nfc.use("Hold the top of your iPhone on the base of the figure.") { try await Figure.read($0) }
                    figure = found
                    let known = await found.named { try await URLSession.shared.data(from: $0).0 }
                    figure = known
                    return known == found ? "It’s an Amiibo, but its name couldn’t be looked up." : "\(known.name) found."
                }
            }
            if !collection.isEmpty {
                Text("My collection").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                ForEach(collection) { figure in
                    HStack(spacing: 16) {
                        portrait(figure, height: 64).frame(width: 64)
                        VStack(alignment: .leading) {
                            Text(figure.name).font(.title3.weight(.semibold))
                            Text(figure.series).font(.body)
                        }
                        Spacer(minLength: 0)
                        Button("Remove \(figure.name)", systemImage: "trash") { $collection.withLock { $0.removeAll { $0.id == figure.id } } }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Theme.danger)
                            .frame(width: 44, height: 44)
                    }
                    Divider()
                }
            }
        }
    }

    private func portrait(_ figure: Figure, height: CGFloat) -> some View {
        AsyncImage(url: figure.image) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

struct BrushHeadView: View {
    @State private var run = ToolRun()
    @State private var head: BrushHead?
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(title: "Toothbrush head", purpose: "Philips Sonicare heads count how long they have been used. See whether yours needs replacing.", run: run) {
            if let head {
                HeroText("\(Int((head.share * 100).rounded()))% used")
                ProgressView(value: min(1, head.share)).tint(Theme.action).accessibilityHidden(true)
                Fact("Brushed for", Duration.seconds(head.usedSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                Fact("Made to last", Duration.seconds(head.targetSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                if !head.madeCode.isEmpty { Fact("Printed code", head.madeCode) }
            }
            ScanButton(title: "Scan a brush head", run: run) {
                head = nil
                run {
                    let found = try await nfc.use("Take the head off and hold it against the top of your iPhone.") { try await BrushHead.read($0) }
                    head = found
                    return found.share >= 1 ? "Time for a new one." : "It’s still good."
                }
            }
        }
    }
}
