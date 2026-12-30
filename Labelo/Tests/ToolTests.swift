import ComposableArchitecture
import Foundation
import Testing
import UIKit
import Vision

@testable import Labelo

@Suite("Code Tests")
struct CodeTests {
    @Test
    func understandsCodes() {
        #expect(ScannedCode(text: #"WIFI:T:WPA;S:Caf\;e;P:a\:b\\c;H:false;;"#).action == .wiFi(.init(name: "Caf;e", password: #"a:b\c"#)))
        #expect(ScannedCode(text: "https://example.com/a").action == .openPage(URL(string: "https://example.com/a")!))
        #expect(ScannedCode(text: "SMSTO:+38761:Hi there").action == .message(number: "+38761", text: "Hi there"))
        #expect(ScannedCode(text: "BEGIN:VCARD\nVERSION:3.0\nFN:Ana\nN:;Ana;;;\nEND:VCARD").action == .contact(.init(name: "Ana", phone: "", email: "")))
        let product = ScannedCode(text: "3017620422003", isProduct: true)
        #expect(product.product == "3017620422003" && product.action == nil)
        // Never offered as something to open.
        for text in ["javascript:alert(1)", "shortcuts://run-shortcut?name=x", "myapp://pay"] { #expect(ScannedCode(text: text).action == nil) }
    }

    @Test
    func writesNetworksItCanRead() {
        let network = WiFiNetwork(name: #"A;B"C"#, password: #"p,\:"#)
        #expect(WiFiNetwork(code: network.code) == network)
        #expect(WiFiNetwork(code: "WIFI:S:;;") == nil)
    }

    @Test
    func makesCodesThatScan() throws {
        let plain = try #require(CodeMakerView.draw("https://example.com", ink: .black, paper: .white, logo: nil))
        #expect(CodeMakerView.isReadable(plain, as: "https://example.com"))
        let logo = UIGraphicsImageRenderer(size: .init(width: 80, height: 80)).image { UIColor.red.setFill(); $0.fill(.init(x: 0, y: 0, width: 80, height: 80)) }
        let marked = try #require(CodeMakerView.draw("https://example.com/menu", ink: .blue, paper: .white, logo: logo))
        #expect(CodeMakerView.isReadable(marked, as: "https://example.com/menu"))
        let faint = try #require(CodeMakerView.draw("https://example.com", ink: .white, paper: .white, logo: nil))
        #expect(!CodeMakerView.isReadable(faint, as: "https://example.com"))
    }

    /// The specimen in ICAO's own standard, Doc 9303.
    @Test
    func readsPassportLines() throws {
        let lines = ["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"]
        let key = try #require(TravelDocumentKey(lines: lines))
        #expect(key.value == "L898902C3674081221204159")
        let card = ["I<UTOD231458907<<<<<<<<<<<<<<<", "7408122F1204159UTO<<<<<<<<<<<6", "ERIKSSON<<ANNA<MARIA<<<<<<<<<<"]
        #expect(TravelDocumentKey(lines: card) == .init(number: "D23145890", birth: "740812", expiry: "120415"))
        #expect(TravelDocumentKey(lines: [lines[0], "L898902C46UTO7408122F1204159ZE184226B<<<<<10"]) == nil)
        #expect(TravelDocumentKey(number: "AB12", birth: "740812", expiry: "120415").value?.hasPrefix("AB12<<<<<") == true)
    }

    @Test
    func makesASearchablePDF() throws {
        let page = UIGraphicsImageRenderer(size: .init(width: 1200, height: 800)).image { context in
            UIColor.white.setFill()
            context.fill(.init(x: 0, y: 0, width: 1200, height: 800))
            ("Warranty until March" as NSString).draw(at: .init(x: 80, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 80)])
        }
        let (url, words) = try DocumentView.pdf([page, page])
        let document = try #require(CGPDFDocument(url as CFURL))
        #expect(document.numberOfPages == 2)
        // Reading text from pictures may not work in every simulator, so only a page with words is checked for them.
        if !words.isEmpty { #expect(words.contains("Warranty")) }
    }
}

@MainActor
@Suite("Automation Tests")
struct AutomationTests {
    @Test
    func onlySendsWhereItIsSafe() {
        func webhook(_ address: String) -> Bool { AfterScan(address: address).webhook != nil }
        #expect(webhook("https://example.com/x") && webhook("http://homeassistant.local:8123/api") && webhook("http://192.168.1.4/x"))
        #expect(!webhook("http://example.com/x") && !webhook("http://192.168.1.4.evil.com") && !webhook("ftp://a.b") && !webhook(""))
        #expect(!webhook("http://172.32.0.1/") && !webhook("http://8.8.8.8/"))
    }

    @Test
    func sendsAScanAsJSON() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let message = AfterScan.Message(.tag(Tag(id: id, name: "Menu", payload: .url(URL(string: "https://example.com/menu")!))), at: Date(timeIntervalSince1970: 0))
        let request = try AfterScan.request(to: URL(string: "https://example.com/hook")!, message, password: "abc")
        #expect(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: String])
        #expect(body["title"] == "Menu" && body["link"] == "https://example.com/menu" && body["event"] == "scan")
        #expect(body["scannedAt"] == "1970-01-01T00:00:00Z" && body["tag"] == id.uuidString)
    }

    @Test
    func onlyOpensHarmlessThingsByItself() {
        #expect(LabelAction.openPage(URL(string: "https://a.b")!).opensByItself && LabelAction.place("Mostar").opensByItself)
        #expect(!LabelAction.call("123").opensByItself && !LabelAction.shortcut("Pay").opensByItself)
        #expect(!LabelAction.openPage(URL(string: "myapp://x")!).opensByItself)
    }

    @Test
    func answersOnlyApps() throws {
        let callback = try #require(Callback(URL(string: "labelo://x-callback-url/scan?x-success=myapp%3A%2F%2Fdone%3Fid%3D7")!))
        let answer = try #require(callback.answer(.init(.content(.url(URL(string: "https://a.b/?q=1&r=2")!), title: ""), at: .now)))
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems
        #expect(answer.scheme == "myapp" && items?.first { $0.name == "id" }?.value == "7")
        #expect(items?.first { $0.name == "link" }?.value == "https://a.b/?q=1&r=2")
        #expect(Callback(URL(string: "labelo://x-callback-url/scan?x-success=https%3A%2F%2Fevil.com")!) == nil)
    }

    @Test
    func writesManyTagsWithNumbers() async {
        let written = LockIsolated<[String]>([]), saved = LockIsolated<[Tag]>([])
        var tag = Tag(name: "Box {n}")
        tag.payload = .text("Shelf {n}")
        let store = TestStore(initialState: EditorFeature.State(tag: tag, isNew: true)) { EditorFeature() } withDependencies: {
            $0.nfcSession.each = { _, work in
                for _ in 0..<3 {
                    var link = TagLink(kind: .type2, serial: Data(), send: { $0 })
                    link.contents = { .init(message: nil, capacity: 500, isWritable: true, result: .empty) }
                    link.write = { message in written.withValue { $0.append(String(decoding: message, as: UTF8.self)) } }
                    _ = await work(link)
                }
            }
            $0.database.save = { tag in saved.withValue { $0.append(tag) } }
        }
        store.exhaustivity = .off
        await store.send(.writeManyTapped)
        await store.receive(\.writtenMany)
        #expect(written.value.count == 3 && written.value[2].contains("Box 3") && written.value[2].contains("Shelf 3"))
        #expect(saved.value.map(\.name) == ["Box 1"])
        #expect(store.state.written == 3)
    }
}

@MainActor
@Suite
struct ReviewMomentTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func waitsForSeveralSuccessesOnDifferentDays() {
        let later = start.addingTimeInterval(3 * 24 * 60 * 60)
        var moment = ReviewMoment()
        #expect(!moment.isRight(at: later, version: "1"))
        for _ in 1..<ReviewMoment.successesNeeded { moment.succeeded(at: start) }
        #expect(!moment.isRight(at: later, version: "1"))
        moment.succeeded(at: start)
        #expect(!moment.isRight(at: start, version: "1"))
        #expect(moment.isRight(at: later, version: "1"))
    }

    @Test
    func asksOnceForEachVersion() {
        let later = start.addingTimeInterval(3 * 24 * 60 * 60)
        var moment = ReviewMoment(successes: 9, firstSuccess: start)
        moment.asked(version: "1")
        for _ in 1...9 { moment.succeeded(at: start) }
        #expect(!moment.isRight(at: later, version: "1"))
        #expect(moment.isRight(at: later, version: "2"))
    }

    @Test
    func asksAfterAnAnswerIsClosedAndNeverOverAProblem() async {
        let clock = TestClock()
        var state = AppFeature.State()
        state.isDeciding = false
        state.scan.result = ResultFeature.State(content: .text("Tea"), isKept: false)
        state.$reviewMoment.withLock { $0 = ReviewMoment(successes: 5, firstSuccess: start) }
        let store = TestStore(initialState: state) { AppFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = start.addingTimeInterval(3 * 24 * 60 * 60)
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { false })
        }
        store.exhaustivity = .off
        await store.send(.scan(.result(.dismiss)))
        await clock.advance(by: .seconds(1))
        await store.receive(\.settledDown) { $0.reviewRequests = 1 }
        #expect(store.state.reviewMoment.successes == 0)

        store.state.$reviewMoment.withLock { $0 = ReviewMoment(successes: 5, firstSuccess: start) }
        await store.send(.scan(.scanFailed(.movedAway)))
        await store.send(.settledDown)
        #expect(store.state.reviewRequests == 1)
    }

    @Test
    func productLookupSaysWhoIsAsking() {
        let request = ProductLookup.request(for: "3017620422003")
        #expect(request.url?.path() == "/api/v2/product/3017620422003.json")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Labelo/") == true)
        #expect(ProductLookup.words(in: Data(#"{"product":{"product_name":"Nutella","brands":"","quantity":"400 g"}}"#.utf8)) == "Nutella, 400 g")
        #expect(ProductLookup.words(in: Data(#"{"status":0}"#.utf8)) == nil)
    }

    @Test
    func tagsAreOfferedOnlyWhenAnotherTagHelps() {
        let helps: [NFCProblem] = [.tagNotSupported, .readOnly, .tooLong(needed: 200, capacity: 137), .settingsLocked]
        let doesNot: [NFCProblem] = [.cancelled, .timedOut, .movedAway, .occupied("Tea"), .writeNotConfirmed, .wrongPassword, .notSupportedOnDevice]
        #expect(helps.allSatisfy(\.needsAnotherTag) && !doesNot.contains(where: \.needsAnotherTag))
    }

    @Test
    func theSphereNeverJumps() {
        let life = Orb.Life()
        var time = Date(timeIntervalSince1970: 0)
        var last = life.moment(at: time, isSearching: false, isPressed: false, isStill: false)
        for frame in 1...3000 {
            // A long pause in the middle, as when another screen covers it.
            time += frame == 1500 ? 90 : 1 / 60
            let next = life.moment(at: time, isSearching: frame % 700 > 350, isPressed: frame % 400 > 390, isStill: false)
            #expect(abs(next.scale - last.scale) < 0.02 && abs(next.phase - last.phase) < 0.15)
            #expect(hypot(next.gaze.x - last.gaze.x, next.gaze.y - last.gaze.y) < 0.03)
            last = next
        }
        #expect(life.moment(at: time, isSearching: false, isPressed: false, isStill: true) == Orb.Life.Moment())
    }
}
