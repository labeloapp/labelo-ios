import CoreNFC
import Foundation
import Testing

@testable import Labelo

@Suite("Tag Codec Tests")
struct TagCodecTests {
    private func roundTrip(_ tag: Tag) throws -> NFCSessionClient.ReadResult {
        let message = try #require(TagCodec.message(for: tag))
        // Through bytes, as it would be on a sticker.
        let records = message.records.map {
            NFCNDEFPayload(format: $0.typeNameFormat, type: $0.type, identifier: $0.identifier, payload: $0.payload)
        }
        return TagCodec.result(from: NFCNDEFMessage(records: records))
    }

    @Test(arguments: [
        Tag(name: "Tomato soup"),
        Tag(name: "Čaj od nane", payload: .text("Jedna kesica.\nPet minuta.")),
        Tag(name: "Curry", payload: .text("Top drawer"), useBy: CalendarDay(year: 2027, month: 3, day: 4)),
        Tag(name: "Washing machine", payload: .url(URL(string: "https://example.com/manual")!)),
        Tag(name: "Pharmacy", payload: LabelAction.call("+387 33 123 456").payload!),
        Tag(name: "Ana", payload: LabelAction.contact(ContactCard(name: "Ana", phone: "+38761222333", email: "ana@example.com")).payload!),
        Tag(name: "Guest Wi-Fi", payload: LabelAction.wiFi(WiFiNetwork(name: "Kuća", password: "p;a:s")).payload!),
        Tag(name: "Dentist", payload: LabelAction.event(EventCard(title: "Dentist", start: Date(timeIntervalSince1970: 1_800_000_060), place: "Hall 2")).payload!),
        Tag(name: "Speaker", payload: LabelAction.bluetooth(BluetoothDevice(name: "JBL", address: "001A7DDA7113")!).payload!),
        Tag(name: "Ana", payload: LabelAction.profile(.youTube, "ana").payload!),
        Tag(name: "Machine", payload: LabelAction.custom(CustomRecord(type: "application/json", text: "{}")).payload!)
    ])
    func survivesTheTrip(tag: Tag) throws {
        #expect(try roundTrip(tag) == .tag(tag))
    }

    @Test
    func fitsOnTheSmallestSticker() throws {
        let tag = Tag(
            name: "Blood pressure tablets", payload: .text("One each morning with food."),
            useBy: CalendarDay(year: 2027, month: 3, day: 4)
        )
        // An NTAG213 holds a message of up to 137 bytes.
        let message = try #require(TagCodec.message(for: tag))
        let sizes = message.records.map { [$0.type.count, $0.identifier.count, $0.payload.count] }
        #expect(message.length <= 137, "\(message.length) bytes, records \(sizes)")
    }

    /// Copying writes these bytes to another tag, so they must match what Core NFC reads.
    @Test
    func bytesReadBackTheSame() throws {
        let long = Tag(name: "Pills", payload: .text(String(repeating: "Take one. ", count: 40)))
        for tag in [Tag(name: "Tea", payload: .url(URL(string: "https://example.com")!)), long] {
            let message = try #require(TagCodec.message(for: tag))
            let data = LiveNFCSession.bytes(of: message)
            #expect(data.count == message.length)
            let copy = try #require(NFCNDEFMessage(data: data))
            #expect(TagCodec.result(from: copy) == .tag(tag))
        }
    }

    @Test
    func readsTagsMadeByVersion1() {
        let json = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Tag 1","payload":{"text":{"_0":"Hello"}}}"#.utf8)
        let old = NFCNDEFPayload(format: .nfcExternal, type: json, identifier: Data("app.labelo".utf8), payload: json)
        let expected = Tag(id: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!, name: "Tag 1", payload: .text("Hello"))
        #expect(TagCodec.result(from: NFCNDEFMessage(records: [old])) == .tag(expected))
    }

    @Test
    func readsOtherPeoplesTags() throws {
        let text = try #require(NFCNDEFPayload.wellKnownTypeTextPayload(string: "Bus stop", locale: Locale(identifier: "en")))
        #expect(TagCodec.result(from: NFCNDEFMessage(records: [text])) == .text("Bus stop"))

        let unknown = NFCNDEFPayload(format: .media, type: Data("a/b".utf8), identifier: Data(), payload: Data([1]))
        #expect(TagCodec.result(from: NFCNDEFMessage(records: [unknown])) == .unknown)

        let empty = NFCNDEFPayload(format: .empty, type: Data(), identifier: Data(), payload: Data())
        #expect(TagCodec.result(from: NFCNDEFMessage(records: [empty])) == .empty)
    }
}
