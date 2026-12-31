import CalendarCore
import SwiftUI

/// What only the person can decide after two devices changed the same thing.
struct ReviewPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let questions = model.questions
        SheetPage(title: "To review", close: "Done") {
            Text(questions.isEmpty ? "You’re all done!" : "\(Phrases.count(questions.count, "question")) about your events").font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.ink).padding(.horizontal, 4).padding(.top, 8)
            if let undo = model.undo {
                HStack {
                    Label(undo.text, systemImage: "checkmark").font(.system(size: Theme.text, weight: .semibold)).foregroundStyle(Hue.green.ink)
                    Spacer(minLength: 8)
                    Button("Undo") { Task { await model.takeBack(undo) } }.buttonStyle(.pill(.clear))
                }.padding(.leading, 16).background(Hue.green.tint, in: .rect(cornerRadius: Theme.innerRadius)).padding(.top, 12)
            }
            ForEach(questions) { question in
                switch question {
                case let .same(a, b): same(question, a, b)
                case let .time(event, times): time(event, times)
                }
            }
        }
    }

    private func same(_ question: Question, _ a: Event, _ b: Event) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Is this one event?").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink)
            Text("They have the same title and time.").font(.system(size: Theme.small)).foregroundStyle(Theme.muted)
            ForEach([a, b]) { event in
                VStack(alignment: .leading, spacing: 2) {
                    TwoLines(title: Phrases.title(event.content), detail: model.phrases.whole(event.content.when))
                    if let more = [event.content.place.filled, event.isFromFile ? "From a file" : nil, event.content.notes.filled.map { "Notes: \($0)" }].compactMap(\.self).joined(separator: "\n").filled { Text(more).font(.system(size: Theme.small)).foregroundStyle(Theme.muted).lineLimit(4) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Theme.quiet, in: .rect(cornerRadius: Theme.innerRadius))
            }
            Text("One event keeps the places, guests and notes of both.").font(.system(size: Theme.small)).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                Button("One event") { Task { await model.answer(question, isSame: true) } }.buttonStyle(.pill(fills: true))
                Button("Two events") { Task { await model.answer(question, isSame: false) } }.buttonStyle(.pill(.quiet, fills: true))
            }
        }.modifier(QuestionCard())
    }

    private func time(_ event: Event, _ times: [When]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("When is \(Phrases.title(event.content))?").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink)
            Text("It was moved on two devices while they were offline.").font(.system(size: Theme.small)).foregroundStyle(Theme.muted)
            ForEach(times, id: \.self) { when in Button(model.phrases.whole(when)) { Task { await model.answer(event, when) } }.buttonStyle(.pill(.quiet, fills: true)) }
        }.modifier(QuestionCard())
    }

    private struct QuestionCard: ViewModifier {
        func body(content: Self.Content) -> some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: Theme.radius)).padding(.top, 14) }
    }
}
