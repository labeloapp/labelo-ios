import ComposableArchitecture
import Contacts
import EventKit
import UIKit

@DependencyClient
struct SystemActions: Sendable {
    var copy: @Sendable (_ text: String) async -> Void
    /// Returns false when the person hasn't allowed Labelo to add contacts.
    var addContact: @Sendable (_ card: ContactCard) async throws -> Bool
    /// Returns false when the person hasn't allowed Labelo to add events.
    var addEvent: @Sendable (_ event: EventCard) async throws -> Bool
}

extension SystemActions: DependencyKey {
    static let liveValue = SystemActions { text in
        await MainActor.run {
            // Other apps don't need to know a Wi-Fi password for long.
            UIPasteboard.general.setItems(
                [[UIPasteboard.typeAutomatic: text]],
                options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(300)]
            )
        }
    } addContact: { card in
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { return false }
        let contact = CNMutableContact()
        contact.givenName = card.name
        if !card.phone.isEmpty {
            contact.phoneNumbers = [CNLabeledValue(label: nil, value: CNPhoneNumber(stringValue: card.phone))]
        }
        if !card.email.isEmpty { contact.emailAddresses = [CNLabeledValue(label: nil, value: card.email as NSString)] }
        let request = CNSaveRequest()
        request.add(contact, toContainerWithIdentifier: nil)
        try store.execute(request)
        return true
    } addEvent: { card in
        let store = EKEventStore()
        // Labelo can add events but never read the calendar.
        guard try await store.requestWriteOnlyAccessToEvents() else { return false }
        let event = EKEvent(eventStore: store)
        event.title = card.title
        event.startDate = card.start
        event.endDate = card.start.addingTimeInterval(3600)
        if !card.place.isEmpty { event.location = card.place }
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
        return true
    }
}

extension DependencyValues {
    var systemActions: SystemActions {
        get { self[SystemActions.self] }
        set { self[SystemActions.self] = newValue }
    }
}

/// Does what a label asks, and says in words what happened when the screen doesn't change.
struct ActionRunner {
    @Dependency(\.openURL) var openURL
    @Dependency(\.systemActions) var system

    func callAsFunction(_ action: LabelAction) async -> String? {
        switch action {
        case .contact(let card):
            do {
                return try await system.addContact(card)
                    ? "\(card.name) is in your contacts."
                    : "Labelo can’t add contacts. You can allow it in the Settings app, under Labelo."
            } catch {
                return "The contact couldn’t be saved. Try again."
            }
        case .wiFi(let network) where network.password.isEmpty:
            await system.copy(network.name)
            return "Name copied. Choose \(network.name) under Wi-Fi in the Settings app. It has no password."
        case .wiFi(let network):
            await system.copy(network.password)
            return "Password copied. Choose \(network.name) under Wi-Fi in the Settings app, then paste."
        case .event(let event):
            do {
                return try await system.addEvent(event)
                    ? "\(event.title) is in your calendar."
                    : "Labelo can’t add events. You can allow it in the Settings app, under Labelo."
            } catch {
                return "The event couldn’t be saved. Try again."
            }
        case .crypto(_, let address):
            await system.copy(address)
            return "Address copied. Paste it in your wallet app."
        case .bluetooth(let device):
            await system.copy(device.address)
            return "Address copied. iPhones can’t connect to Bluetooth from a tag. Choose the device in the Settings app, under Bluetooth."
        case .filament:
            await system.copy(action.summary)
            return "Copied."
        case .secret:
            return "Unlock it with its password."
        case .custom(let record):
            await system.copy(record.text)
            return "Copied."
        default:
            guard let url = action.url, await openURL(url) else { return "This iPhone couldn’t open it." }
            return nil
        }
    }
}
