import SwiftUI
import Speech

/// Dictation options, plus a way to get the on-device speech model ready ahead of time.
struct DictationSettings: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(PermissionsCenter.self) private var permissions
    @State private var locales: [Locale] = []
    @State private var preparing: Double?
    @State private var prepareResult: String?

    var body: some View {
        @Bindable var settings = settings
        Toggle("Dictate when I pinch and hold on a text field", isOn: $settings.dictationEnabled)
        Picker("Language", selection: $settings.dictationLocale) {
            Text("System (\(Locale.current.localizedString(forIdentifier: Locale.current.identifier) ?? Locale.current.identifier))").tag("")
            if !settings.dictationLocale.isEmpty && !locales.contains(where: { $0.identifier == settings.dictationLocale }) {
                Text("\(settings.dictationLocale) (model unavailable)").tag(settings.dictationLocale)
            }
            ForEach(locales, id: \.identifier) { locale in
                Text(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier).tag(locale.identifier)
            }
        }
        Picker("Insert text by", selection: $settings.insertionMode) {
            ForEach(InsertionMode.allCases) { Text($0.title).tag($0) }
        }
        LabeledContent("Speech engine", value: engineDescription)
        HStack {
            if let preparing {
                ProgressView(value: preparing).frame(maxWidth: 200)
                Text("\(Int(preparing * 100))%").monospacedDigit().foregroundStyle(.secondary)
            } else {
                Button("Check speech model") { Task { await prepare() } }
            }
            if let prepareResult { Text(prepareResult).font(.caption).foregroundStyle(.secondary) }
        }
        if permissions.state(.microphone) != .granted || permissions.state(.speech) != .granted {
            Text("Needs Microphone and Speech Recognition permission (below). You'll be asked the first time you dictate.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Text("Speech is recognized on this Mac only. If on-device recognition isn't available, dictation shows an error instead of using a server.")
            .font(.caption).foregroundStyle(.secondary)
            .task {
                if #available(macOS 26.0, *) {
                    locales = await SpeechTranscriber.installedLocales.sorted { $0.identifier < $1.identifier }
                } else {
                    locales = SFSpeechRecognizer.supportedLocales()
                        .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
                        .sorted { $0.identifier < $1.identifier }
                }
            }
    }

    private var engineDescription: String {
        if #available(macOS 26.0, *) { return "SpeechAnalyzer (on-device)" }
        return "SFSpeechRecognizer (on-device only)"
    }

    private func prepare() async {
        prepareResult = nil
        preparing = 0
        let transcriber = DictationService.defaultTranscriber()
        let box = MainActorMailbox<Double> { values in if let v = values.last { preparing = v } }
        do {
            try await transcriber.prepare(locale: settings.resolvedDictationLocale) { box.post($0) }
            prepareResult = "Ready."
        } catch {
            prepareResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        preparing = nil
    }
}
