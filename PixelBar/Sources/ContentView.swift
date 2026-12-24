import SwiftUI

struct Item: Codable, Identifiable {
    var id = UUID()
    var icon: String
    var name: String
    var target: String
    var isShortcut = false

    var url: URL? {
        if isShortcut {
            var c = URLComponents(string: "shortcuts://run-shortcut")!
            c.queryItems = [URLQueryItem(name: "name", value: target)]
            return c.url
        }
        return URL(string: target)
    }

    static let defaults = [
        Item(icon: "✈️", name: "telegram", target: "tg://"),
        Item(icon: "▶️", name: "youtube", target: "youtube://"),
        Item(icon: "🎵", name: "music", target: "music://"),
        Item(icon: "🗺️", name: "maps", target: "maps://"),
        Item(icon: "⚡️", name: "команды", target: "shortcuts://")
    ]
}

struct Key: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minWidth: 62, minHeight: 48)
            .background(Color(white: configuration.isPressed ? 0.4 : 0.22), in: RoundedRectangle(cornerRadius: 5))
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.smooth(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    // Блюр как при раскрытии iPhone Duo: плавно и всё сильнее к краю
    func duo(_ room: CGSize) -> some View {
        visualEffect { content, proxy in
            let x = proxy.frame(in: .scrollView).midX
            let half = max(1, (proxy.bounds(of: .scrollView)?.width ?? 2) / 2)
            let side = (x - half) / half
            // у начала и конца ленты блюра нет
            let edge = min(1, max(0, (side < 0 ? room.width : room.height) / 90))
            let d = min(1, max(0, (abs(side) - 0.4) / 0.6)) * edge
            return content
                .blur(radius: d * d * 18)
                .brightness(-0.35 * d)
                .rotation3DEffect(.degrees(side < 0 ? -55 * d : 55 * d), axis: (x: 0, y: 1, z: 0))
        }
    }
}

struct ContentView: View {
    @StateObject private var monitor = Monitor()
    @AppStorage("items") private var saved = Data()
    @State private var items: [Item] = []
    @State private var adding = false
    @State private var failed = false
    // сколько ленты осталось слева (width) и справа (height)
    @State private var room = CGSize.zero
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollViewReader { proxy in
                HStack(spacing: 8) {
                    Button("esc") { withAnimation(.smooth(duration: 0.6)) { proxy.scrollTo("start", anchor: .leading) } }
                    strip
                    Button { UIScreen.main.brightness = UIScreen.main.brightness > 0.5 ? 0.25 : 0.9 } label: { Image(systemName: "sun.max.fill") }
                    Button { adding = true } label: { Image(systemName: "plus") }
                }
                .buttonStyle(Key())
                .padding(10)
                .background(Color(white: 0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(LinearGradient(colors: [Color(white: 0.45), Color(white: 0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.13)).offset(y: 12))
                .rotation3DEffect(.degrees(18), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .padding(.horizontal, 8)
            }
        }
        .onAppear { items = (try? JSONDecoder().decode([Item].self, from: saved)) ?? Item.defaults }
        .sheet(isPresented: $adding) { AddView { items.append($0); save() } }
        .alert("Не открылось. Проверь, что приложение установлено и ссылка верная", isPresented: $failed) {}
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Color.clear.frame(width: 12, height: 1).id("start")
                ForEach(items) { item in
                    Button("\(item.icon) \(item.name)") { run(item) }
                        .contextMenu {
                            Button("Удалить", role: .destructive) { items.removeAll { $0.id == item.id }; save() }
                        }
                    .duo(room)
                }
                stat("cpu", monitor.cpu).duo(room)
                stat("memorychip", monitor.ram).duo(room)
                stat("internaldrive", monitor.disk).duo(room)
                stat("battery.100", monitor.battery).duo(room)
                Label(monitor.heat, systemImage: "thermometer.medium")
                    .font(.system(size: 14)).foregroundStyle(.gray).padding(.horizontal, 12).duo(room)
                Color.clear.frame(width: 24, height: 1)
            }
        }
        .onScrollGeometryChange(for: CGSize.self) { g in
            CGSize(width: g.contentOffset.x, height: g.contentSize.width - g.containerSize.width - g.contentOffset.x)
        } action: { _, new in room = new }
        .frame(height: 66)
    }

    private func stat(_ symbol: String, _ value: Double) -> some View {
        Label("\(Int(value * 100))%", systemImage: symbol)
            .font(.system(size: 14).monospacedDigit()).foregroundStyle(.gray).padding(.horizontal, 12)
    }

    private func run(_ item: Item) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if item.target.hasPrefix("app:") || item.target.hasPrefix("keys:") { sendToPC(item.target); return }
        guard let url = item.url else { failed = true; return }
        openURL(url) { ok in if !ok { failed = true } }
    }

    private func sendToPC(_ target: String) {
        let parts = target.split(separator: ":", maxSplits: 1).map(String.init)
        var c = URLComponents()
        c.scheme = "http"
        c.host = UserDefaults.standard.string(forKey: "pcHost")
        c.port = 8765
        c.path = "/run"
        c.queryItems = [URLQueryItem(name: "code", value: UserDefaults.standard.string(forKey: "pcCode")),
                        URLQueryItem(name: parts[0], value: parts.count > 1 ? parts[1] : "")]
        // "+" в адресе иначе может потеряться
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c.url else { failed = true; return }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 3)) { _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            if !ok { DispatchQueue.main.async { failed = true } }
        }.resume()
    }

    private func save() { saved = (try? JSONEncoder().encode(items)) ?? Data() }
}

struct AddView: View {
    let done: (Item) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("pcHost") private var host = ""
    @AppStorage("pcCode") private var code = ""
    @State private var icon = "⭐️"
    @State private var name = ""
    @State private var value = ""
    @State private var kind = 0
    private let hints = ["Точное название команды", "Ссылка, например tg://", "Имя из programs.txt, например chrome", "Клавиши, например ctrl+s"]

    var body: some View {
        NavigationStack {
            Form {
                Picker("Что делает", selection: $kind) {
                    Text("Команда").tag(0)
                    Text("Ссылка").tag(1)
                    Text("Программа ПК").tag(2)
                    Text("Клавиши ПК").tag(3)
                }
                TextField("Эмодзи", text: $icon)
                TextField("Подпись на кнопке", text: $name)
                TextField(hints[kind], text: $value)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if kind > 1 {
                    Section("Комп") {
                        TextField("Адрес, например 192.168.1.5", text: $host).keyboardType(.decimalPad)
                        TextField("Код из окна программы", text: $code)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
            }
            .toolbar {
                Button("Добавить") {
                    let prefix = kind == 2 ? "app:" : kind == 3 ? "keys:" : ""
                    done(Item(icon: icon, name: name, target: prefix + value, isShortcut: kind == 0))
                    dismiss()
                }
                .disabled(name.isEmpty || value.isEmpty)
            }
        }
    }
}
