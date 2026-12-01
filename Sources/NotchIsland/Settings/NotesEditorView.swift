import SwiftUI

/// The Notes window: a scratchpad and a to-do list. The notch shows them; you write here.
struct NotesEditorView: View {
    @ObservedObject var notes: NotesStore
    @State private var newTodo = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                Label("Scratchpad", systemImage: "note.text")
                    .font(.headline)
                    .padding([.top, .horizontal], 14)
                TextEditor(text: $notes.scratchpad)
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(10)
            }
            .frame(minWidth: 280)
            .background(Color(nsColor: .textBackgroundColor))

            VStack(alignment: .leading, spacing: 8) {
                Label("To-Do", systemImage: "checklist")
                    .font(.headline)
                HStack {
                    TextField("Add a to-do", text: $newTodo)
                        .textFieldStyle(.roundedBorder)
                        .focused($addFocused)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(newTodo.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                List {
                    ForEach(notes.todos) { item in
                        HStack {
                            Button { notes.toggle(item) } label: {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            Text(item.text)
                                .strikethrough(item.done)
                                .foregroundStyle(item.done ? .secondary : .primary)
                            Spacer()
                            Button { notes.remove(item) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
                HStack {
                    Text("\(notes.openTodos.count) to do").foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Completed") { notes.clearDone() }
                        .disabled(!notes.todos.contains(where: \.done))
                }
                .font(.callout)
            }
            .padding(14)
            .frame(minWidth: 260)
        }
        .frame(minWidth: 600, minHeight: 380)
        .onAppear { addFocused = true }
    }

    private func add() {
        notes.add(newTodo)
        newTodo = ""
    }
}
