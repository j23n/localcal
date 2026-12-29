import CalendarCore
import CalendarShare
import Contacts
import SwiftUI

/// Who the person knows: from the People app where it's there, and otherwise
/// from Contacts, if they allow it. Without either, guests are plain names.
@Observable
final class PeopleModel {
    enum Access { case notAsked, allowed, denied }

    private(set) var people: [KnownPerson] = []
    private(set) var source = Directory.Source.none
    private(set) var permission = Access.notAsked
    @ObservationIgnored var onChange: (() -> Void)?
    private let demo: [KnownPerson]?

    init(demo: [KnownPerson]? = nil) {
        self.demo = demo
        if let demo { (people, source, permission) = (demo, .people, .allowed) } else { readAccess() }
    }

    private func readAccess() {
        permission = switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        // Also when the person picked only some.
        default: .allowed
        }
    }

    func ask() async {
        guard demo == nil else { return }
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        await refresh()
    }

    func refresh() async {
        guard demo == nil else { return }
        readAccess()
        let found: (people: [KnownPerson], source: Directory.Source)
        if let shared = await Self.shared() { found = (shared, .people) } else if permission == .allowed { found = (await Self.contacts(), .contacts) } else { found = ([], .none) }
        guard found.people != people || found.source != source else { return }
        (people, source) = found
        onChange?()
    }

    /// What People left. `nil` without it.
    @concurrent private static func shared() async -> [KnownPerson]? {
        do { return try SharePlace.people?.file(PeopleSnapshot.fileName).flatMap { try PeopleSnapshot.read($0) }?.people } catch {
            AppModel.log.error("Couldn’t read what People shares: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    @concurrent private static func contacts() async -> [KnownPerson] {
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)] + [CNContactNicknameKey, CNContactEmailAddressesKey, CNContactOrganizationNameKey, CNContactBirthdayKey].map { $0 as any CNKeyDescriptor }
        var result: [KnownPerson] = []
        do {
            try CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                guard let name = CNContactFormatter.string(from: contact, style: .fullName)?.filled else { return }
                let emails = contact.emailAddresses.compactMap { Guest.address($0.value as String) }
                let birthday = contact.birthday.flatMap { date in date.month.flatMap { month in date.day.flatMap { Birthday(year: date.year, month: month, day: $0) } } }
                let company = contact.organizationName.filled.flatMap { $0 == name ? nil : $0 }
                result.append(KnownPerson(id: "contact:" + contact.identifier, name: name, nickname: contact.nickname.filled, emails: emails, detail: company ?? emails.first, birthday: birthday))
            }
        } catch { AppModel.log.error("Couldn’t read the contacts: \(String(describing: type(of: error)), privacy: .public)") }
        return result
    }
}
