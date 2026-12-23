import SwiftUI
import AVFoundation
import Speech
import UserNotifications

struct Message: Identifiable { let id = UUID(); let text: String; let isYou: Bool }
struct Item: Codable, Identifiable { var id = UUID(); var title: String; var time: Date }

struct ContentView: View {
    @State private var chat: [Message] = []
    @State private var input = ""
    @State private var appointments: [Item] = []
    @State private var reminders: [Item] = []
    @State private var name = UserDefaults.standard.string(forKey: "name") ?? ""
    @State private var listening = false
    @State private var showIcons = false
    let speaker = AVSpeechSynthesizer()
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @State private var audioEngine = AVAudioEngine()
    @State private var request: SFSpeechAudioBufferRecognitionRequest?

    var body: some View {
        VStack {
            HStack {
                Spacer()
                VStack {
                    Text("🤖 My Assistant").font(.title2).bold()
                    Text("Appointments • Reminders • Voice").font(.caption).foregroundColor(.gray)
                }
                Spacer()
                Button(action: { showIcons = true }) {
                    Image(systemName: "paintbrush.fill").foregroundColor(.white)
                        .frame(width: 44, height: 44).background(Color.purple).clipShape(Circle())
                }
            }.padding(.horizontal).padding(.top)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(chat) { msg in
                            HStack {
                                if msg.isYou { Spacer() }
                                Text(msg.text).padding(12)
                                    .background(msg.isYou ? Color.blue : Color.gray.opacity(0.25))
                                    .foregroundColor(.white).cornerRadius(18)
                                if !msg.isYou { Spacer() }
                            }.id(msg.id)
                        }
                    }.padding()
                }
                .onChange(of: chat.count) { _ in if let last = chat.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            HStack(spacing: 8) {
                Button(action: listen) {
                    Image(systemName: "mic.fill").foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .background(listening ? Color.red : Color.green).clipShape(Circle())
                }
                TextField("Type or talk...", text: $input)
                    .textFieldStyle(.roundedBorder).onSubmit { handle(input) }
                Button(action: { handle(input) }) {
                    Image(systemName: "paperplane.fill").foregroundColor(.white)
                        .frame(width: 50, height: 50).background(Color.blue).clipShape(Circle())
                }
            }.padding()
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showIcons) {
            VStack(spacing: 20) {
                Text("Change Logo").font(.title2).bold().padding(.top)
                Text("Tap one, then check your home screen").foregroundColor(.gray)
                Button("✨ Black Spark") { changeIcon("SparkBlack") }
                    .frame(maxWidth: .infinity).padding().background(Color.black).foregroundColor(.white).cornerRadius(16)
                Button("✨ Yellow Spark") { changeIcon("SparkYellow") }
                    .frame(maxWidth: .infinity).padding().background(Color.orange).foregroundColor(.white).cornerRadius(16)
                Button("✨ White Spark") { changeIcon("SparkWhite") }
                    .frame(maxWidth: .infinity).padding().background(Color.white).foregroundColor(.black).cornerRadius(16)
                Button("🤖 Default Blue") { changeIcon(nil) }
                    .frame(maxWidth: .infinity).padding().background(Color.blue).foregroundColor(.white).cornerRadius(16)
                Spacer()
            }.padding()
        }
        .onAppear {
            load()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            SFSpeechRecognizer.requestAuthorization { _ in }
            AVAudioSession.sharedInstance().requestRecordPermission { _ in }
            if chat.isEmpty { addBot("Hello\(name.isEmpty ? "" : " \(name)")! Tap the mic and talk to me, or type help. Tap paintbrush to change logo.", speak: false) }
        }
    }
    func changeIcon(_ iconName: String?) {
        guard UIApplication.shared.supportsAlternateIcons else { addBot("This iPhone does not support changing icons."); return }
        UIApplication.shared.setAlternateIconName(iconName) { error in
            DispatchQueue.main.async {
                showIcons = false
                addBot(error == nil ? "✅ Logo changed! Check your home screen." : "Logo error: \(error!.localizedDescription)")
            }
        }
    }
    func save() {
        let e = JSONEncoder()
        UserDefaults.standard.set(try? e.encode(appointments), forKey: "appointments")
        UserDefaults.standard.set(try? e.encode(reminders), forKey: "reminders")
        UserDefaults.standard.set(name, forKey: "name")
    }
    func load() {
        let d = JSONDecoder()
        if let data = UserDefaults.standard.data(forKey: "appointments"), let v = try? d.decode([Item].self, from: data) { appointments = v }
        if let data = UserDefaults.standard.data(forKey: "reminders"), let v = try? d.decode([Item].self, from: data) { reminders = v }
    }
    func speak(_ text: String) {
        let clean = text.replacingOccurrences(of: "[🤖✅⏰🔔✨]", with: "", options: .regularExpression)
        let u = AVSpeechUtterance(string: clean); u.voice = AVSpeechSynthesisVoice(language: "en-US"); speaker.speak(u)
    }
    func addBot(_ text: String, speak shouldSpeak: Bool = true) { chat.append(Message(text: text, isYou: false)); if shouldSpeak { speak(text) } }
    func notify(title: String, at date: Date) {
        let content = UNMutableNotificationContent(); content.title = "🔔 Reminder"; content.body = title; content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: date), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
    }
    func parseTime(_ t: String) -> Date {
        var date = Date()
        if let m = t.range(of: #"in (\d+) (minute|hour)"#, options: .regularExpression) {
            let parts = String(t[m]).split(separator: " "); let n = Int(parts[1]) ?? 5
            return date.addingTimeInterval(Double(parts[2] == "hour" ? n * 3600 : n * 60))
        }
        if t.contains("tomorrow") { date = Calendar.current.date(byAdding: .day, value: 1, to: date)! }
        if let m = t.range(of: #"at (\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#, options: .regularExpression) {
            let s = String(t[m]); let nums = s.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
            var hour = Int(nums.first ?? "9") ?? 9; let minute = nums.count > 1 ? Int(nums[1]) ?? 0 : 0
            if s.contains("pm") && hour < 12 { hour += 12 }; if s.contains("am") && hour == 12 { hour = 0 }
            date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: date)!
        }
        return date
    }
    func brain(_ raw: String) -> String {
        let t = raw.lowercased(); let fmt = DateFormatter(); fmt.dateStyle = .medium; fmt.timeStyle = .short
        if t.contains("change logo") || t.contains("change icon") { DispatchQueue.main.async { showIcons = true }; return "Pick your logo ✨" }
        if t == "help" { return "Say:\n• Book appointment tomorrow at 3pm with Ahmed\n• Remind me in 10 minutes to drink water\n• Show appointments\n• Change logo\n• What is gravity?" }
        if t.contains("appointment") && (t.contains("book") || t.contains("schedule") || t.contains("make")) {
            let when = parseTime(t); let title = raw.components(separatedBy: "with ").last ?? "Appointment"
            appointments.append(Item(title: title, time: when)); save(); notify(title: "Appointment: \(title)", at: when)
            return "✅ Booked \(title) on \(fmt.string(from: when))"
        }
        if t.hasPrefix("remind me") {
            let when = parseTime(t); let title = raw.components(separatedBy: "to ").last ?? raw
            reminders.append(Item(title: title, time: when)); save(); notify(title: title, at: when)
            return "⏰ Okay, I'll remind you to \(title) at \(fmt.string(from: when))"
        }
        if t.contains("show appointments") { return appointments.isEmpty ? "No appointments yet." : appointments.enumerated().map { "\($0.offset+1). \($0.element.title) - \(fmt.string(from: $0.element.time))" }.joined(separator: "\n") }
        if t.contains("show reminders") { return reminders.isEmpty ? "No reminders yet." : reminders.enumerated().map { "\($0.offset+1). \($0.element.title) - \(fmt.string(from: $0.element.time))" }.joined(separator: "\n") }
        if t.hasPrefix("my name is") { name = String(raw.dropFirst(10)).trimmingCharacters(in: .whitespaces); save(); return "Nice to meet you, \(name)." }
        let knowledge = ["capital of france":"The capital of France is Paris.","capital of saudi":"The capital of Saudi Arabia is Riyadh.","speed of light":"The speed of light is about 299,792 kilometers per second.","gravity":"Gravity pulls objects toward each other. On Earth, 9.8 meters per second squared.","largest planet":"Jupiter is the largest planet."]
        for (k, v) in knowledge where t.contains(k) { return v }
        if t.contains("time") { let f = DateFormatter(); f.timeStyle = .short; return "It's \(f.string(from: Date()))" }
        if t.hasPrefix("hi") || t.hasPrefix("hello") { return "Hello\(name.isEmpty ? "" : " \(name)")! Need an appointment, reminder, or answer?" }
        return "Try: change logo, book appointment tomorrow at 3pm with Sara, remind me in 5 minutes to call mom, or type help."
    }
    func handle(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespaces); guard !clean.isEmpty else { return }
        chat.append(Message(text: clean, isYou: true)); input = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { addBot(brain(clean)) }
    }
    func listen() {
        if listening { audioEngine.stop(); request?.endAudio(); listening = false; return }
        do {
            let session = AVAudioSession.sharedInstance(); try session.setCategory(.record, mode: .measurement); try session.setActive(true)
            request = SFSpeechAudioBufferRecognitionRequest()
            guard let request = request, let recognizer = recognizer else { return }
            request.shouldReportPartialResults = false
            let inputNode = audioEngine.inputNode; inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputNode.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
            audioEngine.prepare(); try audioEngine.start(); listening = true
            recognizer.recognitionTask(with: request) { result, error in
                if let result = result, result.isFinal { DispatchQueue.main.async { listening = false; audioEngine.stop(); handle(result.bestTranscription.formattedString) } }
                if error != nil { DispatchQueue.main.async { listening = false } }
            }
        } catch { addBot("Mic error. Allow microphone in Settings.") }
    }
}