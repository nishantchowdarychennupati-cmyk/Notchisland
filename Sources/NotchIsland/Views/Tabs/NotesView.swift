import SwiftUI

/// Notes tab: your scratchpad and to-dos at a glance. Tick to-dos off right here;
/// write in the Notes window (the island never takes your keyboard).
struct NotesView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var notes: NotesStore
    let accent: Color

    init(model: IslandModel, accent: Color) {
        self.model = model
        notes = model.notes
        self.accent = accent
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle("Scratchpad", symbol: "note.text", color: .yellow)
                    Spacer()
                    Button { model.search.show(for: .note) } label: { Image(systemName: "plus") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .hint("Add a line")
                    if notes.scratchpad.contains(where: { !$0.isWhitespace }) {
                        Button { model.sendToAppleNotes() } label: { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(IconButtonStyle(size: 20))
                            .hint("Send a copy to Apple’s Notes")
                    }
                    Button { model.openNotes() } label: { Image(systemName: "square.and.pencil") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .hint("Open the Notes window")
                }
                if notes.scratchpad.isEmpty {
                    EmptyHint(symbol: "note.text", text: "Ideas, numbers, half a sentence", button: "Write Something…") { model.search.show(for: .note) }
                } else { ScrollView(.vertical, showsIndicators: false) {
                    LongText(pieces: notes.scratchpadPieces, spacing: 2)
                        .font(.system(size: 13))
                        .lineSpacing(2)
                        .foregroundStyle(Color.white.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                } }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    CardTitle("To-Do", symbol: "checklist", color: accent)
                    Spacer()
                    if !notes.todos.isEmpty {
                        Text("\(notes.openTodos.count) left")
                            .font(.system(size: 11, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.55))
                            .contentTransition(.numericText())
                    }
                    Button { model.search.show(for: .todo) } label: { Image(systemName: "plus") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .hint("Add a to-do")
                }
                if notes.todos.isEmpty {
                    EmptyHint(symbol: "checklist", text: "Nothing to do yet", button: "Add One…") { model.search.show(for: .todo) }
                } else { ScrollView(.vertical, showsIndicators: false) {
                    Rows(count: notes.todos.count, spacing: 1) {
                        ForEach(notes.todos) { item in
                            Button { withAnimation(islandSpring) { notes.toggle(item) } } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundStyle(item.done ? accent : Color.white.opacity(0.6))
                                        .contentTransition(.symbolEffect(.replace))
                                    Text(item.text)
                                        .font(.system(size: 12, weight: .medium))
                                        .strikethrough(item.done)
                                        .foregroundStyle(item.done ? Color.white.opacity(0.4) : Color.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(RowButtonStyle())
                        }
                    }
                } }
            }
            .movesAlong(with: notes.todos.map(\.id))
            .padding(12)
            .frame(width: 240)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
    }
}
