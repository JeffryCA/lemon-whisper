import SwiftUI

@MainActor
final class RewriteBubbleState: ObservableObject {
    enum Phase { case editing, recording, transcribing, rewriting }
    @Published var phase = Phase.editing
    @Published var instruction = ""
    @Published var hint = "How should this read?"
    var submitted = false
    var cancelled = false

    func submit() {
        guard phase == .editing else { return }
        submitted = true
        NSApp.stopModal()
    }

    func receiveSpeech(_ text: String) {
        guard phase == .transcribing, !cancelled else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { hint = "Try speaking again…" }
        else { instruction += (instruction.isEmpty ? "" : " ") + words }
        phase = .editing
    }
}

final class RewritePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 { onCancel?(); return true }
        return super.performKeyEquivalent(with: event)
    }
}

struct RewriteBubble: View {
    @ObservedObject var state: RewriteBubbleState
    @ObservedObject var controller: LemonWhisperController

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.grid.2x3.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 38)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .help("Drag to move")
                .accessibilityLabel("Move rewrite bubble")
            switch state.phase {
            case .editing:
                RewriteInstructionField(state: state)
            case .recording: Text("Listening…")
            case .transcribing: Text("Transcribing…")
            case .rewriting: Text("Rewriting…")
            }
            Spacer(minLength: 0)
            if state.phase == .editing || state.phase == .recording {
                Button { controller.toggleRecording() } label: {
                    Image(systemName: state.phase == .recording ? "stop.fill" : "mic")
                        .foregroundStyle(state.phase == .recording ? Color.red : Color.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!controller.canStartNewRecording && !controller.isRecording)
                .accessibilityLabel(state.phase == .recording ? "Stop dictating" : "Dictate instructions")
                if state.phase == .editing {
                    Button { state.submit() } label: {
                        Image(systemName: "checkmark").fontWeight(.semibold)
                            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                            .frame(width: 34, height: 34).background(.primary, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel("Rewrite")
                }
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Working")
            }
        }
        .font(.system(size: 15)).padding(.leading, 9).padding(.trailing, 9)
        .frame(height: 50)
        .background {
            Capsule().fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        }
        .overlay(Capsule().strokeBorder(LemonChrome.subtleBorder))
        .padding(3)
    }
}

private struct RewriteInstructionField: NSViewRepresentable {
    let state: RewriteBubbleState

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.initialFirstResponder = self
            window.makeFirstResponder(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let state: RewriteBubbleState
        init(_ state: RewriteBubbleState) { self.state = state }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { state.instruction = field.stringValue }
        }
        @objc func submit(_ sender: NSTextField) {
            state.instruction = sender.stringValue
            state.submit()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(state) }
    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 15)
        field.setAccessibilityLabel("Rewrite instructions")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit(_:))
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        field.placeholderString = state.hint
        if field.stringValue != state.instruction { field.stringValue = state.instruction }
    }
}
