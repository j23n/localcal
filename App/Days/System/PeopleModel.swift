import CalendarCore
import CalendarShare
import Contacts
import CryptoKit
import ImageIO
import SwiftUI

/// Who the person knows: from the People app where it's there, and otherwise
/// from Contacts, if they allow it. Without either, guests are plain names.
@Observable
final class PeopleModel {
    enum Access { case notAsked, allowed, denied }

    private(set) var people: [KnownPerson] = []
    private(set) var source = Directory.Source.none
    private(set) var permission = Access.notAsked
    /// Why what People shares can't be read. `nil` also when it shares nothing.
    private(set) var problem: String?
    @ObservationIgnored var onChange: (() -> Void)?
    private let demo: [KnownPerson]?
    /// Photos that were shown already, by the names of their files.
    @ObservationIgnored private var photos: [String: Image]

    init(demo: [KnownPerson]? = nil, photos: [String: Image] = [:]) {
        (self.demo, self.photos) = (demo, photos)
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
        let shared = await Self.shared()
        problem = shared.problem
        if let people = shared.people { found = (people, .people) } else if permission == .allowed { found = (await Self.contacts(), .contacts) } else { found = ([], .none) }
        guard found.people != people || found.source != source else { return }
        (people, source) = found
        let names = Set(people.compactMap(\.photo))
        photos = photos.filter { names.contains($0.key) }
        onChange?()
    }

    // MARK: Photos

    /// A photo that was read before.
    func knownPhoto(_ name: String) -> Image? { photos[name] }

    /// `nil` when it can't be read, and then the initials stay.
    func photo(_ name: String) async -> Image? {
        if let known = photos[name] { return known }
        guard demo == nil, let photo = await Self.read(name) else { return nil }
        photos[name] = photo
        return photo
    }

    @concurrent private static func read(_ name: String) async -> Image? {
        do {
            guard let path = PeopleSnapshot.photoPath(name), let data = try SharePlace.people?.file(path)?.readData() else { return nil }
            // No larger than the largest avatar needs, whatever is in the file.
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 128,
            ] as CFDictionary) else { return nil }
            return Image(decorative: image, scale: 1)
        } catch {
            AppModel.log.error("Couldn’t read a photo that People shares: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    // MARK: Reading

    /// What People left. Without it, `people` is `nil`.
    @concurrent private static func shared() async -> (people: [KnownPerson]?, problem: String?) {
        let again = "Turn sharing off and on again in People’s settings."
        do {
            guard let place = SharePlace.people, place.has(PeopleSnapshot.fileName) else { return (nil, nil) }
            guard let file = try place.file(PeopleSnapshot.fileName) else { return (nil, "Its key is missing. \(again)") }
            guard let snapshot = try PeopleSnapshot.read(file) else { return (nil, "It’s from another version of People. Update both apps.") }
            return (snapshot.people, nil)
        } catch {
            AppModel.log.error("Couldn’t read what People shares: \(String(describing: type(of: error)), privacy: .public)")
            if error is CryptoKitError { return (nil, "It doesn’t fit its key. \(again)") }
            // A Keychain error says its number, and the others say nothing personal.
            return (nil, (error as? ShareKey.Failure)?.description ?? error.localizedDescription)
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
                result.append(KnownPerson(id: KnownPerson.contactPrefix + contact.identifier, name: name, nickname: contact.nickname.filled, emails: emails, detail: company ?? emails.first, birthday: birthday))
            }
        } catch { AppModel.log.error("Couldn’t read the contacts: \(String(describing: type(of: error)), privacy: .public)") }
        return result
    }
}
