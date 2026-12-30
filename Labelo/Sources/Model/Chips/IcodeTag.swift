import Foundation

/// The settings NXP's ICODE tags add to an ordinary Type 5 tag, as used by libraries and shops.
struct IcodeTag {
    let custom: @Sendable (_ code: Int, _ data: Data) async throws -> Data

    enum Password: UInt8, CaseIterable, Identifiable, Sendable {
        case read = 0x01, write = 0x02, alarm = 0x10

        var id: Self { self }
        var title: String {
            switch self {
            case .read: "Reading"
            case .write: "Writing"
            case .alarm: "Shop alarm and family"
            }
        }
    }

    enum Change: Equatable, Sendable {
        case alarm(Bool)
        case password(Password, old: Data, new: Data)
        /// Asks for the write password before anything on the tag can be changed.
        case protect(Bool, password: Data)
    }

    /// The chip sends two random bytes, and a password is only ever sent mixed with them.
    private func prove(_ password: Password, _ code: Data) async throws -> Data {
        let random = try await custom(0xB2, Data())
        guard random.count >= 2, code.count == 4 else { throw NFCProblem.tagNotSupported }
        let mask = Data(random.suffix(2)) + Data(random.suffix(2))
        do { _ = try await custom(0xB3, Data([password.rawValue]) + (code ^ mask)) } catch { throw NFCProblem.wrongPassword }
        return mask
    }

    func make(_ change: Change) async throws {
        switch change {
        case .alarm(let on):
            _ = try await custom(on ? 0xA2 : 0xA3, Data())
        case .password(let kind, let old, let new):
            let mask = try await prove(kind, old)
            _ = try await custom(0xB4, Data([kind.rawValue]) + (new ^ mask))
        case .protect(let on, let password):
            _ = try await prove(.write, password)
            // From block 0 to the end, with writing protected or everything open.
            _ = try await custom(0xB6, Data([0x00, on ? 0x20 : 0x00]))
        }
    }

    /// The alarm answers with a fixed pattern when it is on, and not at all when it is off.
    func isAlarmOn() async -> Bool { ((try? await custom(0xA5, Data()))?.count ?? 0) >= 8 }
    func signature() async -> Data? {
        guard let data = try? await custom(0xBD, Data()), data.count >= 32 else { return nil }
        return Data(data.suffix(32))
    }
}
