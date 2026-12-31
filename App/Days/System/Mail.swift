import CalendarCore
import SwiftUI
#if os(iOS)
import EventKit
import EventKitUI
import MessageUI
#endif

/// An email with a calendar file. The person sends it themselves.
struct OutgoingMail: Identifiable {
    let id = UUID()
    var to: [String]
    var subject: String
    var text: String
    var fileName: String
    var file: Data

    /// The file on the disk, for apps that take one.
    func written() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "mail-\(id.uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: fileName)
        try file.write(to: url)
        return url
    }

    /// A name for the file that every system takes.
    static func fileName(_ title: String) -> String {
        let name = title.map { $0.isLetter || $0.isNumber || $0 == " " ? $0 : " " }.reduce(into: "") { if $1 != " " || $0.last != " " { $0.append($1) } }
        return (String(name.prefix(60)).filled ?? "Event") + ".ics"
    }
}

extension View {
    /// Opens the person's mail app with it. `done` hears whether it was sent, as
    /// far as the system says so.
    func mail(_ mail: Binding<OutgoingMail?>, done: @escaping (Bool) -> Void) -> some View { modifier(MailSheet(mail: mail, done: done)) }
}

private struct MailSheet: ViewModifier {
    @Binding var mail: OutgoingMail?
    let done: (Bool) -> Void

    func body(content: Self.Content) -> some View {
        #if os(iOS)
        content.sheet(item: $mail) { mail in
            let finish = { (isSent: Bool) in self.mail = nil; done(isSent) }
            if MFMailComposeViewController.canSendMail() { MailComposer(mail: mail, onFinish: finish).ignoresSafeArea() } else { ShareSheet(mail: mail, onFinish: finish).presentationDetents([.medium, .large]) }
        }
        #else
        content.onChange(of: mail?.id) {
            guard let mail else { return }
            self.mail = nil
            MacMail.shared.open(mail, done)
        }
        #endif
    }
}

#if os(iOS)
/// Apple's own email sheet.
private struct MailComposer: UIViewControllerRepresentable {
    let mail: OutgoingMail
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.setToRecipients(mail.to)
        controller.setSubject(mail.subject)
        controller.setMessageBody(mail.text, isHTML: false)
        controller.addAttachmentData(mail.file, mimeType: "text/calendar", fileName: mail.fileName)
        controller.mailComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(_ onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: (any Error)?) { onFinish(result == .sent) }
    }
}

/// For someone who uses another mail app than Apple's.
private struct ShareSheet: UIViewControllerRepresentable {
    let mail: OutgoingMail
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [mail.text, (try? mail.written()) as Any?].compactMap(\.self), applicationActivities: nil)
        controller.completionWithItemsHandler = { _, isDone, _, _ in onFinish(isDone) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Apple's own page about an event of another calendar, where it can be changed.
struct DeviceEventPage: UIViewControllerRepresentable {
    let event: EKEvent
    let store: EKEventStore
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onFinish: () -> Void
        init(_ onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { onFinish() }
    }
}
#else
/// The Mac's mail app.
private final class MacMail: NSObject, NSSharingServiceDelegate {
    static let shared = MacMail()
    private var done: ((Bool) -> Void)?

    func open(_ mail: OutgoingMail, _ done: @escaping (Bool) -> Void) {
        guard let service = NSSharingService(named: .composeEmail), let file = try? mail.written(), service.canPerform(withItems: [mail.text, file]) else { return done(false) }
        self.done = done
        (service.recipients, service.subject, service.delegate) = (mail.to, mail.subject, self)
        service.perform(withItems: [mail.text, file])
    }

    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { done?(true); done = nil }
    func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: any Error) { done?(false); done = nil }
}
#endif
