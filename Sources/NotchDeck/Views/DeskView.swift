import SwiftUI

/// The Desk tab: the tools that are on, as chips, and the chosen one below.
struct DeskView: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(desk.tools) { tool in
                    Chip(title: tool.title, selected: desk.current == tool) {
                        model.isEditingText = false
                        desk.selected = tool
                    }
                    .accessibilityAddTraits(desk.current == tool ? .isSelected : [])
                }
                Spacer()
                if desk.saveFailed {
                    Label("Couldn't be saved", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.failure)
                }
            }
            .frame(height: 22)

            switch desk.current {
            case .notes: NotesTool()
            case .todo: TodoTool()
            case .countdown: CountdownTool()
            case .teleprompter: TeleprompterTool()
            case .typewriter: TypewriterTool()
            case .shell: ShellTool()
            case nil: EmptyView()
            }
        }
        // Leaving the tab hands the keyboard back, so the notch can close again.
        .onDisappear { model.isEditingText = false }
    }
}

/// Text you can write in. It takes the keyboard only after a click, and Esc or closing the notch gives it back.
private struct DeskEditor: View {
    @EnvironmentObject var model: NotchModel
    @Binding var text: String
    let placeholder: String
    /// Ready to type at once, for when a button already said "edit".
    var startsEditing = false
    var isPaper = false
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isEditing {
                TextEditor(text: $text)
                    .font(font)
                    .foregroundStyle(ink)
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
                    .onAppear { isFocused = true }
                    .accessibilityLabel(placeholder)
            } else {
                // A button as tall as the box, so a click anywhere starts writing and long text still scrolls.
                GeometryReader { box in
                    AdaptiveScroll(axis: .vertical) {
                        Button(action: begin) {
                            Text(text.isEmpty ? placeholder : text)
                                .font(font)
                                .foregroundStyle(text.isEmpty ? (isPaper ? ink.opacity(0.6) : Theme.tertiary) : ink)
                                .multilineTextAlignment(.leading)
                                // Lines the text up with where the editor puts it.
                                .padding(.horizontal, 5)
                                .frame(maxWidth: .infinity, minHeight: box.size.height, alignment: .topLeading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit")
                    }
                }
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isPaper ? Color(red: 0.93, green: 0.91, blue: 0.86) : Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.accent.opacity(isEditing ? 0.7 : 0), lineWidth: 1)
        )
        .onChange(of: model.isEditingText) { _, editing in if !editing { isEditing = false } }
        .onAppear { if startsEditing { begin() } }
    }

    private var font: Font { isPaper ? .custom("American Typewriter", size: 14) : .system(size: 12.5) }
    private var ink: Color { isPaper ? Color(red: 0.15, green: 0.13, blue: 0.12) : .white }

    private func begin() {
        isEditing = true
        model.isEditingText = true
    }
}

private struct NotesTool: View {
    @EnvironmentObject var desk: DeskStore

    var body: some View {
        DeskEditor(text: $desk.content.notes, placeholder: String(localized: "Click to write a note"))
    }
}

// MARK: - Shell

private struct ShellTool: View {
    @EnvironmentObject var shell: ShellRunner
    @EnvironmentObject var model: NotchModel
    @State private var isTyping = false
    @State private var draft = ""

    private var status: String {
        switch shell.state {
        case .idle: String(localized: "Runs in your home folder")
        case .running: String(localized: "Running")
        case .finished(0): String(localized: "Done")
        case .finished(let code): String(localized: "Ended with code \(code)")
        case .stopped: String(localized: "Stopped")
        case .failed(let reason): reason
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isTyping {
                    DeskField(placeholder: String(localized: "Type a command and press Return"), text: $draft) {
                        guard !shell.isRunning else { return }
                        shell.run(draft)
                    }
                } else {
                    Button {
                        isTyping = true
                        model.isEditingText = true
                    } label: {
                        Text(shell.command.isEmpty ? String(localized: "Click to type a command") : shell.command)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(shell.command.isEmpty ? Theme.tertiary : Color.white)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if shell.isRunning {
                    PillButton(title: String(localized: "Stop"), symbol: "stop.fill") { shell.stop() }
                } else if shell.state != .idle {
                    PillButton(title: String(localized: "Clear"), symbol: "trash") { shell.clear() }
                }
            }
            .frame(height: 24)

            ScrollViewReader { reader in
                AdaptiveScroll(axis: .vertical) {
                    Text(shell.output.wasCut ? String(localized: "Earlier output was dropped.\n") + shell.output.text : shell.output.text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .alwaysLeftToRight()
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: shell.output) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.45)))
            .overlay(alignment: .bottomTrailing) {
                Text(status)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(white: 0.16)))
                    .padding(8)
            }
        }
        .onChange(of: model.isEditingText) { _, editing in if !editing { isTyping = false } }
    }
}

/// A sheet of paper with the sound of keys.
private struct TypewriterTool: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        DeskEditor(text: $desk.content.page, placeholder: String(localized: "Click to start typing"), isPaper: true)
            .onChange(of: desk.content.page) { old, new in
                guard desk.typewriterSounds, model.isEditingText, new.count > old.count else { return }
                new.last == "\n" && old.last != "\n" ? KeySounds.ringBell() : KeySounds.strike()
            }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    desk.typewriterSounds.toggle()
                } label: {
                    Image(systemName: desk.typewriterSounds ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.7))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.black.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(desk.typewriterSounds ? String(localized: "Turn off key sounds") : String(localized: "Turn on key sounds"))
                .accessibilityLabel("Key sounds")
                .accessibilityValue(desk.typewriterSounds ? "On" : "Off")
                .padding(8)
            }
    }
}

// MARK: - To-do

private struct TodoTool: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var model: NotchModel
    @State private var isAdding = false
    @State private var draft = ""

    private var openCount: Int { desk.content.todos.filter { !$0.isDone }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if isAdding {
                    DeskField(placeholder: String(localized: "What needs doing? Press Return to add"), text: $draft) {
                        desk.content.addTodo(draft)
                        draft = ""
                    }
                } else {
                    Text(openCount == 0 ? "Nothing left to do" : "\(openCount) left to do")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    if desk.content.todos.contains(where: \.isDone) {
                        PillButton(title: String(localized: "Clear done"), symbol: "checkmark") {
                            desk.content.todos.removeAll(where: \.isDone)
                        }
                    }
                    if desk.content.todos.count < DeskContent.todoLimit {
                        PillButton(title: String(localized: "Add"), symbol: "plus") {
                            isAdding = true
                            model.isEditingText = true
                        }
                    }
                }
            }
            .frame(height: 24)

            if desk.content.todos.isEmpty {
                Text("Add something and it stays here until you tick it off.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AdaptiveScroll(axis: .vertical) {
                    VStack(spacing: 5) {
                        ForEach($desk.content.todos) { $todo in
                            TodoRow(todo: $todo) { desk.content.todos.removeAll { $0.id == todo.id } }
                        }
                    }
                }
            }
        }
        .onChange(of: model.isEditingText) { _, editing in
            guard !editing else { return }
            isAdding = false
            draft = ""
        }
    }
}

private struct TodoRow: View {
    @Binding var todo: DeskContent.Todo
    let onDelete: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                todo.isDone.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(todo.isDone ? Theme.accent : Theme.secondary)
                    Text(todo.text)
                        .font(.system(size: 12))
                        .strikethrough(todo.isDone)
                        .foregroundStyle(todo.isDone ? Theme.tertiary : Color.white)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(todo.text)
            .accessibilityValue(todo.isDone ? "Done" : "Not done")
            IconButton(symbol: "xmark", size: 8, diameter: 18, help: String(localized: "Delete"), action: onDelete)
                .opacity(isHovering ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
        .onHover { isHovering = $0 }
        .contextMenu { Button("Delete", action: onDelete) }
    }
}

/// One line of text that has the keyboard from the moment it appears. Return submits, Esc closes it.
struct DeskField: View {
    let placeholder: String
    @Binding var text: String
    let onSubmit: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .focused($isFocused)
            .onSubmit {
                onSubmit()
                isFocused = true
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(0.1)))
            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.7), lineWidth: 1))
            .onAppear { isFocused = true }
    }
}

// MARK: - Countdown

private struct CountdownTool: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var model: NotchModel
    @State private var isAdding = false
    @State private var title = ""
    @State private var date = Date()

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isAdding {
                    DeskField(placeholder: String(localized: "What are you counting down to?"), text: $title, onSubmit: add)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.stepperField)
                        .labelsHidden()
                        .fixedSize()
                    Chip(title: String(localized: "Add"), selected: true, action: add)
                } else {
                    Text("Days until the dates you're looking forward to")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    if desk.content.countdowns.count < DeskContent.countdownLimit {
                        PillButton(title: String(localized: "Add"), symbol: "plus") {
                            date = Date()
                            isAdding = true
                            model.isEditingText = true
                        }
                    }
                }
            }
            .frame(height: 24)

            if desk.content.countdowns.isEmpty {
                Text("Add a date, like a launch or a holiday, to see how many days are left.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Checked every minute while it's on screen, so the number changes at midnight.
                TimelineView(.everyMinute) { context in
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(desk.content.countdowns) { countdown in
                            card(countdown, now: context.date)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .onChange(of: model.isEditingText) { _, editing in
            guard !editing else { return }
            isAdding = false
            title = ""
        }
    }

    private func add() {
        if desk.content.addCountdown(title, on: date) { model.isEditingText = false }
    }

    private func card(_ countdown: DeskContent.Countdown, now: Date) -> some View {
        let days = countdown.days(from: now)
        return VStack(alignment: .leading, spacing: 2) {
            Text(DeskContent.Countdown.label(days: days))
                .font(.rounded(17))
                .foregroundStyle(days == 0 ? Theme.accent : Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(countdown.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Text(countdown.date, format: .dateTime.day().month().year())
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 68)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        .overlay(alignment: .topTrailing) { DeleteOnHover { desk.content.countdowns.removeAll { $0.id == countdown.id } } }
        .contextMenu { Button("Delete") { desk.content.countdowns.removeAll { $0.id == countdown.id } } }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Delete") { desk.content.countdowns.removeAll { $0.id == countdown.id } }
    }
}

/// A small ✕ that shows while the pointer is over its corner's card.
private struct DeleteOnHover: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        IconButton(symbol: "xmark", size: 8, diameter: 18, help: String(localized: "Delete"), action: action)
            .opacity(isHovering ? 1 : 0)
            .padding(5)
            .onHover { isHovering = $0 }
    }
}

// MARK: - Teleprompter

private struct TeleprompterTool: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var model: NotchModel
    @State private var isWriting = false
    @EnvironmentObject var voice: VoiceListener
    @State private var textHeight: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var follower = ScriptFollower(script: "")
    @State private var voiceOffset: CGFloat = 0
    /// Playing by voice, whether or not it's heard anything yet.
    @State private var isFollowing = false
    /// Whether the notch was already pinned before playing kept it open.
    @State private var wasPinned: Bool?

    private var hasScript: Bool { !desk.content.script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        if isWriting || !hasScript {
            HStack(alignment: .top, spacing: 8) {
                DeskEditor(
                    text: $desk.content.script, placeholder: String(localized: "Click to write or paste your script"),
                    startsEditing: isWriting)
                if hasScript { Chip(title: String(localized: "Read"), selected: true) { stopWriting() } }
            }
            // Typing the first character mustn't switch to the reading view.
            .onChange(of: model.isEditingText) { _, editing in isWriting = editing }
        } else {
            HStack(spacing: 10) {
                script
                controls
            }
            .onDisappear(perform: pause)
            .onChange(of: voice.isListening) { _, listening in if !listening, isFollowing { pause() } }
            .onChange(of: desk.followsVoice) { _, _ in finish() }
        }
    }

    private var script: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !desk.prompter.isPlaying)) { context in
            let offset = desk.followsVoice ? voiceOffset : min(desk.prompter.offset(at: context.date), textHeight)
            Color.clear
                .overlay(alignment: .top) {
                    Text(desk.content.script)
                        .font(.system(size: 21, weight: .semibold))
                        .lineSpacing(5)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .background(
                            GeometryReader { geometry in
                                Color.clear.onChange(of: geometry.size, initial: true) { _, size in
                                    textHeight = size.height
                                    textWidth = size.width
                                }
                            }
                        )
                        .offset(y: 26 - offset)
                        .animation(desk.followsVoice ? .easeOut(duration: 0.6) : nil, value: voiceOffset)
                }
                .clipped()
                .mask(LinearGradient(colors: [.white, .white, .clear], startPoint: .top, endPoint: .bottom))
                .onChange(of: textHeight > 0 && offset >= textHeight) { _, finished in if finished, !desk.followsVoice { finish() } }
                .overlay(alignment: .bottom) {
                    if let problem = voice.problem, desk.followsVoice {
                        Text(problem.message).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.failure)
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        VStack(spacing: 7) {
            IconButton(
                symbol: isPlaying ? "pause.fill" : desk.followsVoice ? "mic.fill" : "play.fill", size: 13, diameter: 36, filled: true,
                help: isPlaying
                    ? String(localized: "Pause")
                    : desk.followsVoice ? String(localized: "Start and follow my voice") : String(localized: "Start scrolling")
            ) {
                isPlaying ? pause() : play()
            }
            if desk.followsVoice {
                Text(isFollowing ? "Listening" : "Follows\nyour voice")
                    .font(.system(size: 10, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(isFollowing ? Theme.accent : Theme.secondary)
                    .frame(height: 47)
            } else {
                HStack(spacing: 6) {
                    IconButton(symbol: "minus", help: String(localized: "Slower")) {
                        desk.prompter.changeSpeed(by: -Prompter.step, at: Date())
                    }
                    .disabled(desk.prompter.speed <= Prompter.speeds.lowerBound)
                    IconButton(symbol: "plus", help: String(localized: "Faster")) {
                        desk.prompter.changeSpeed(by: Prompter.step, at: Date())
                    }
                    .disabled(desk.prompter.speed >= Prompter.speeds.upperBound)
                }
                Text("Speed \(Int(desk.prompter.speed / Prompter.step))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 6) {
                IconButton(symbol: "arrow.counterclockwise", help: String(localized: "Back to the start")) { finish() }
                IconButton(symbol: "pencil", help: String(localized: "Edit the script")) {
                    pause()
                    isWriting = true
                }
            }
        }
        .frame(width: 70)
    }

    private var isPlaying: Bool { isFollowing || desk.prompter.isPlaying }

    /// Reading keeps the notch open, even with the pointer elsewhere.
    private func play() {
        wasPinned = model.isPinned
        model.isPinned = true
        guard desk.followsVoice else { return desk.prompter.play(at: Date()) }
        if follower.words.isEmpty || follower.isFinished {
            follower = ScriptFollower(script: desk.content.script)
            voiceOffset = 0
        }
        isFollowing = true
        voice.onWords = { follow($0) }
        voice.start()
    }

    /// Keeps the line being read at the top, right below the camera.
    private func follow(_ transcript: String) {
        guard isFollowing, follower.hear(transcript) else { return }
        if follower.isFinished { return finish() }
        guard let location = follower.location else { return }
        voiceOffset =
            textHeight
            * ScriptLayout.share(
                at: location, in: desk.content.script, width: textWidth, font: .systemFont(ofSize: 21, weight: .semibold), lineSpacing: 5)
    }

    private func pause() {
        guard isPlaying else { return }
        isFollowing = false
        voice.stop()
        voice.onWords = nil
        desk.prompter.pause(at: Date())
        if let wasPinned { model.isPinned = wasPinned }
        wasPinned = nil
    }

    private func finish() {
        pause()
        desk.prompter.restart()
        follower = ScriptFollower(script: "")
        voiceOffset = 0
    }

    private func stopWriting() {
        model.isEditingText = false
        isWriting = false
        finish()
    }
}
