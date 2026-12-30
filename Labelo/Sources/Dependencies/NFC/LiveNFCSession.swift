import CoreNFC
import Foundation

extension NFCSessionClient {
    static var live: NFCSessionClient {
        let session = LiveNFCSession()
        return NFCSessionClient { tag, replacing in
            _ = try await session.run(.write(tag, replacing: replacing))
        } read: {
            guard case .content(let content) = try await session.run(.read) else { throw NFCProblem.movedAway }
            return content
        } inspect: {
            guard case .report(let report) = try await session.run(.inspect) else { throw NFCProblem.movedAway }
            return report
        } copy: { message, replacing in
            _ = try await session.run(.copy(message, replacing: replacing))
        } erase: { serial in
            _ = try await session.run(.erase(serial: serial))
        } lock: { serial in
            _ = try await session.run(.lock(serial: serial))
        } change: { change, serial in
            _ = try await session.run(.change(change, serial: serial))
        } run: { commands, kind in
            guard case .answers(let answers) = try await session.run(.commands(commands, kind)) else { throw NFCProblem.movedAway }
            return answers
        } open: { prompt, work in
            _ = try await session.run(.open(prompt, work))
        } each: { prompt, work in
            _ = try await session.run(.each(prompt, work))
        }
    }
}

/// Runs one scan at a time. Every property is only touched on `queue`,
/// which is also where Core NFC delivers its callbacks.
final class LiveNFCSession: NSObject, @unchecked Sendable {
    enum Job {
        case read
        case write(Tag, replacing: Bool)
        case inspect
        case copy(Data, replacing: Bool)
        case erase(serial: String)
        case lock(serial: String)
        case change(TagChange, serial: String)
        case commands([Data], RawCommand.Kind)
        case open(String, @Sendable (TagLink) async throws -> Void)
        case each(String, @Sendable (TagLink) async -> NextTag)
    }

    enum Outcome {
        case done
        case content(ReadResult)
        case report(TagReport)
        case answers([RawCommand.Answer])
    }

    typealias ReadResult = NFCSessionClient.ReadResult

    private let queue = DispatchQueue(label: "app.labelo.nfc")
    private var session: NFCTagReaderSession?
    private var continuation: CheckedContinuation<Outcome, any Error>?
    private var job: Job = .read
    /// The tag just dealt with, which is often still lying there.
    private var lastSerial: String?

    func run(_ job: Job) async throws -> Outcome {
        guard NFCTagReaderSession.readingAvailable else { throw NFCProblem.notSupportedOnDevice }

        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.continuation == nil, let session = NFCTagReaderSession(
                    pollingOption: [.iso14443, .iso15693, .iso18092], delegate: self, queue: self.queue
                ) else {
                    continuation.resume(throwing: NFCProblem.systemBusy)
                    return
                }
                self.job = job
                self.lastSerial = nil
                self.session = session
                self.continuation = continuation
                session.alertMessage = switch job {
                case .read, .inspect, .commands: "Hold the top of your iPhone on the tag."
                case .copy: "Hold the top of your iPhone on the tag to copy onto."
                case .erase: "Hold the top of your iPhone on the tag to erase."
                case .lock: "Hold the top of your iPhone on the tag to lock."
                case .change: "Hold the top of your iPhone on the same tag. Keep still until it buzzes."
                case .open(let prompt, _), .each(let prompt, _): prompt
                case .write(let tag, _): "Hold the top of your iPhone on the tag for \(tag.name)."
                }
                session.begin()
            }
        }
    }

    private func finish(_ result: Outcome, message: String) {
        session?.alertMessage = message
        session?.invalidate()
        continuation?.resume(returning: result)
        reset()
    }

    private func fail(_ problem: NFCProblem) {
        session?.invalidate(errorMessage: problem.title)
        continuation?.resume(throwing: problem)
        reset()
    }

    private func reset() {
        continuation = nil
        session = nil
    }
}

extension LiveNFCSession: NFCTagReaderSessionDelegate {
    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: any Error) {
        // Finishing a scan also ends here. By then this session is no longer the current one.
        guard session === self.session else { return }
        let problem: NFCProblem = switch (error as? NFCReaderError)?.code {
        case .readerSessionInvalidationErrorUserCanceled: .cancelled
        case .readerSessionInvalidationErrorSystemIsBusy: .systemBusy
        case .readerSessionInvalidationErrorSessionTimeout: .timedOut
        default: .movedAway
        }
        // A row of tags has no last one, so closing the scan is how it normally ends.
        if case .each = job, [.cancelled, .timedOut].contains(problem) {
            continuation?.resume(returning: .done)
        } else {
            continuation?.resume(throwing: problem)
        }
        reset()
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard tags.count == 1, let detected = tags.first else {
            session.alertMessage = "There is more than one tag here. Move the others away."
            queue.asyncAfter(deadline: .now() + 1) { session.restartPolling() }
            return
        }

        let tag: any NFCNDEFTag
        switch detected {
        case .iso7816(let found): tag = found
        case .feliCa(let found): tag = found
        case .iso15693(let found): tag = found
        case .miFare(let found): tag = found
        @unknown default: return fail(.tagNotSupported)
        }

        session.connect(to: detected) { error in
            guard error == nil else {
                // One missed tag shouldn't end a whole row of them.
                if case .each = self.job { return session.restartPolling() }
                return self.fail(.movedAway)
            }
            // These talk to the chip itself, so what is written on the tag doesn't matter.
            switch self.job {
            case .change(let change, let serial):
                guard serial == Self.serial(of: detected) else { return self.fail(.differentTag) }
                return self.work(message: "Done.") { try await Self.make(change, on: detected); return .done }
            case .commands(let commands, let kind):
                return self.work(message: "Done.") {
                    .answers(await RawCommand.run(commands, send: try RawCommand.link(to: detected, kind: kind)))
                }
            case .open(_, let work):
                return self.work(message: "Done.") { try await work(TagLink(detected)); return .done }
            case .each(_, let work):
                return self.next(detected, work)
            default: break
            }
            tag.queryNDEFStatus { status, capacity, error in
                if error != nil || status == .notSupported, case .inspect = self.job {
                    // A card that can't hold a label still has details worth showing.
                    return self.inspect(detected, message: nil, content: .empty, status: .notSupported, capacity: 0)
                }
                guard error == nil else { return self.fail(.movedAway) }
                guard status != .notSupported else { return self.fail(.tagNotSupported) }

                self.readMessage(of: tag) { message in
                    let content = message.map(TagCodec.result(from:)) ?? .empty
                    switch self.job {
                    case .read:
                        self.finish(.content(content), message: content.summary ?? "This tag is blank.")
                    case .write(let label, let replacing):
                        guard let new = TagCodec.message(for: label) else { return self.fail(.writeNotConfirmed) }
                        let isSameLabel = if case .tag(let old) = content { old.id == label.id } else { false }
                        self.write(
                            new, replacing: replacing || isSameLabel, over: content, to: tag, status: status,
                            capacity: capacity, message: "\(label.name) is on the tag.", detected: detected
                        )
                    case .copy(let data, let replacing):
                        guard let new = NFCNDEFMessage(data: data) else { return self.fail(.writeNotConfirmed) }
                        self.write(
                            new, replacing: replacing, over: content, to: tag, status: status,
                            capacity: capacity, message: "The copy is ready.", detected: detected
                        )
                    case .erase(let serial):
                        guard serial == Self.serial(of: detected) else { return self.fail(.differentTag) }
                        let blank = NFCNDEFMessage(records: [
                            NFCNDEFPayload(format: .empty, type: Data(), identifier: Data(), payload: Data())
                        ])
                        self.write(
                            blank, replacing: true, over: content, to: tag, status: status,
                            capacity: capacity, message: "The tag is blank.", detected: detected
                        )
                    case .lock(let serial):
                        guard serial == Self.serial(of: detected) else { return self.fail(.differentTag) }
                        guard status == .readWrite else { return self.fail(.readOnly) }
                        guard content != .empty else { return self.fail(.blank) }
                        tag.writeLock { error in
                            guard error == nil else { return self.explainRefusal(by: detected) }
                            self.finish(.done, message: "The tag is locked.")
                        }
                    case .inspect:
                        self.inspect(detected, message: message, content: content, status: status, capacity: capacity)
                    case .change, .commands, .open, .each:
                        break
                    }
                }
            }
        }
    }

    private func inspect(
        _ tag: NFCTag, message: NFCNDEFMessage?, content: ReadResult, status: NFCNDEFStatus, capacity: Int
    ) {
        let current = session
        Task {
            let found = await TagInspector.inspect(tag) { try? await current?.connect(to: tag) }
            queue.async {
                // Reading a large memory takes a moment. The person may have closed this scan by now.
                guard let current, current === self.session else { return }
                let isBlank = content == .empty
                let holdsRecords = status != .notSupported
                self.finish(.report(TagReport(
                    chip: found.chip, maker: found.maker, serial: Self.serial(of: tag),
                    used: isBlank ? 0 : message?.length ?? 0, capacity: capacity,
                    isWritable: status == .readWrite, holdsRecords: holdsRecords,
                    records: message.map(TagCodec.descriptions(of:)) ?? [],
                    rawRecords: message.map(TagCodec.rawDescriptions(of:)) ?? [],
                    facts: found.facts, memory: found.memory,
                    message: isBlank ? nil : message.map(Self.bytes(of:)),
                    title: holdsRecords ? content.summary ?? "This tag is blank" : found.chip,
                    password: found.password, countsScans: found.countsScans, needsSetUp: !holdsRecords && found.needsSetUp
                )), message: "Tag checked.")
            }
        }
    }

    /// Runs commands on the chip, then ends this scan with the result.
    private func work(message: String, _ work: @escaping () async throws -> Outcome) {
        let current = session
        Task {
            let result: Result<Outcome, any Error>
            do { result = .success(try await work()) } catch { result = .failure(error) }
            queue.async {
                guard let current, current === self.session else { return }
                switch result {
                case .success(let outcome): self.finish(outcome, message: message)
                case .failure(let error): self.fail(error as? NFCProblem ?? .movedAway)
                }
            }
        }
    }

    private func next(_ tag: NFCTag, _ work: @escaping @Sendable (TagLink) async -> NextTag) {
        let current = session, serial = Self.serial(of: tag)
        guard serial != lastSerial, let link = try? TagLink(tag) else {
            return queue.asyncAfter(deadline: .now() + 0.4) { current?.restartPolling() }
        }
        Task {
            let next = await work(link)
            queue.async {
                guard let current, current === self.session else { return }
                switch next {
                case .finish(let words): self.finish(.done, message: words)
                case .another(let words):
                    self.lastSerial = serial
                    current.alertMessage = words
                    self.queue.asyncAfter(deadline: .now() + 0.4) { current.restartPolling() }
                }
            }
        }
    }

    private static func make(_ change: TagChange, on tag: NFCTag) async throws {
        if case .setUp = change, case .iso15693(let tag) = tag { return try await TagSetUp.setUp(tag) }
        guard case .miFare(let chip) = tag, chip.mifareFamily == .ultralight else { throw NFCProblem.tagNotSupported }
        let changer = TagChanger { try await chip.sendMiFareCommand(commandPacket: $0) }
        switch change {
        case .addPassword(let password): try await changer.addPassword(password)
        case .removePassword(let password): try await changer.removePassword(password)
        case .countScans(let on): try await changer.countScans(on)
        case .setUp: try await changer.setUp()
        }
    }

    /// A tag with a password looks changeable until it refuses, so ask it before blaming the person's hand.
    private func explainRefusal(by tag: NFCTag) {
        guard case .miFare(let chip) = tag, chip.mifareFamily == .ultralight else { return fail(.movedAway) }
        let current = session
        work(message: "") {
            try? await current?.connect(to: tag)
            let changer = TagChanger { try await chip.sendMiFareCommand(commandPacket: $0) }
            throw await changer.isPasswordProtected() ? NFCProblem.passwordProtected : .movedAway
        }
    }

    private func readMessage(of tag: any NFCNDEFTag, then handle: @escaping (NFCNDEFMessage?) -> Void) {
        tag.readNDEF { message, error in
            if error == nil || (error as? NFCReaderError)?.code == .ndefReaderSessionErrorZeroLengthMessage {
                handle(message)
            } else {
                self.fail(.movedAway)
            }
        }
    }

    private func write(
        _ message: NFCNDEFMessage, replacing: Bool, over content: ReadResult,
        to tag: any NFCNDEFTag, status: NFCNDEFStatus, capacity: Int, message success: String, detected: NFCTag
    ) {
        guard status == .readWrite else { return fail(.readOnly) }
        // Someone who can't see the sticker can't tell they picked up the wrong one, so check for them.
        if !replacing, let words = content.summary { return fail(.occupied(words)) }
        guard message.length <= capacity else {
            return fail(.tooLong(needed: message.length, capacity: capacity))
        }

        tag.writeNDEF(message) { error in
            guard error == nil else { return self.explainRefusal(by: detected) }
            self.readMessage(of: tag) { written in
                let result = written.map(TagCodec.result(from:)) ?? .empty
                guard result == TagCodec.result(from: message) else { return self.fail(.writeNotConfirmed) }
                self.finish(.done, message: success)
            }
        }
    }

    private static func serial(of tag: NFCTag) -> String {
        let id: Data = switch tag {
        case .miFare(let tag): tag.identifier
        case .iso15693(let tag): tag.identifier
        case .iso7816(let tag): tag.identifier
        case .feliCa(let tag): tag.currentIDm
        @unknown default: Data()
        }
        return id.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Core NFC can read a message from bytes but not turn one back into them.
    static func bytes(of message: NFCNDEFMessage) -> Data {
        var data = Data()
        for (index, record) in message.records.enumerated() {
            let isShort = record.payload.count < 256
            var header = record.typeNameFormat.rawValue
            if index == 0 { header |= 0x80 }
            if index == message.records.count - 1 { header |= 0x40 }
            if isShort { header |= 0x10 }
            if !record.identifier.isEmpty { header |= 0x08 }
            data.append(header)
            data.append(UInt8(record.type.count))
            if isShort {
                data.append(UInt8(record.payload.count))
            } else {
                withUnsafeBytes(of: UInt32(record.payload.count).bigEndian) { data.append(contentsOf: $0) }
            }
            if !record.identifier.isEmpty { data.append(UInt8(record.identifier.count)) }
            data += record.type + record.identifier + record.payload
        }
        return data
    }
}
