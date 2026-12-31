import SwiftUI

@main
struct DominoApp: App {
    var body: some Scene {
        WindowGroup { BoardView().preferredColorScheme(.dark) }
    }
}

struct Player: Identifiable, Codable {
    var id = UUID()
    var name: String
    var moves: [Int] = []
    var total: Int { moves.reduce(0, +) }
}

let felt = Color(red: 0.06, green: 0.24, blue: 0.19)
let ivory = Color(red: 0.96, green: 0.94, blue: 0.88)
let pip = Color(red: 0.80, green: 0.22, blue: 0.20)

struct BoardView: View {
    @State private var players = BoardView.load()
    @State private var drafts: [UUID: String] = [:]
    @State private var confirmReset = false

    static func load() -> [Player] {
        if let data = UserDefaults.standard.data(forKey: "players"),
           let saved = try? JSONDecoder().decode([Player].self, from: data) {
            return saved
        }
        return (1...4).map { Player(name: "Pemain \($0)") }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Skor Domino").font(.title.bold())
                Spacer()
                Stepper("\(players.count) pemain", onIncrement: {
                    if players.count < 8 { players.append(Player(name: "Pemain \(players.count + 1)")) }
                }, onDecrement: {
                    if players.count > 2 { players.removeLast() }
                })
                .fixedSize()
            }
            GeometryReader { geo in
                let width = max(110, (geo.size.width - CGFloat(players.count - 1) * 8) / CGFloat(players.count))
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach($players) { $player in
                            column($player).frame(width: width, height: geo.size.height)
                        }
                    }
                }
            }
            Button("Mulai ronde baru") { confirmReset = true }
                .foregroundColor(ivory)
        }
        .padding()
        .foregroundColor(ivory)
        .background(felt.ignoresSafeArea())
        .confirmationDialog("Hapus semua skor?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Hapus skor", role: .destructive) {
                for i in players.indices { players[i].moves = [] }
            }
        }
        .onChange(of: players.map { "\($0.name)\($0.moves)" }) { _ in
            UserDefaults.standard.set(try? JSONEncoder().encode(players), forKey: "players")
        }
    }

    func column(_ player: Binding<Player>) -> some View {
        let p = player.wrappedValue
        let best = players.map(\.total).max() ?? 0
        return VStack(spacing: 8) {
            VStack(spacing: 4) {
                TextField("Nama", text: player.name)
                    .font(.headline)
                Rectangle().fill(felt.opacity(0.4)).frame(height: 2)
                Text("\(p.total)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .multilineTextAlignment(.center)
            .padding(10)
            .foregroundColor(felt)
            .background(ivory)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(pip, lineWidth: best > 0 && p.total == best ? 4 : 0))

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(p.moves.enumerated()), id: \.offset) { i, move in
                        Menu {
                            Button("Hapus baris ini", role: .destructive) {
                                player.wrappedValue.moves.remove(at: i)
                            }
                        } label: {
                            HStack {
                                Text(move >= 0 ? "+\(move)" : "\(move)")
                                Spacer()
                                Text("\(p.moves.prefix(i + 1).reduce(0, +))").bold()
                            }
                            .monospacedDigit()
                            .foregroundColor(ivory)
                            .padding(.horizontal, 6)
                        }
                    }
                }
            }

            TextField("+10 / -5", text: Binding(
                get: { drafts[p.id] ?? "" },
                set: { drafts[p.id] = $0 }))
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.center)
                .padding(10)
                .background(Color.black.opacity(0.25))
                .cornerRadius(8)
                .onSubmit { add(player) }
            Button { add(player) } label: {
                Text("Tambah").bold().frame(maxWidth: .infinity).padding(10)
                    .background(pip).cornerRadius(8)
            }
        }
    }

    func add(_ player: Binding<Player>) {
        let id = player.wrappedValue.id
        let text = (drafts[id] ?? "").replacingOccurrences(of: " ", with: "")
        guard let value = Int(text), abs(value) <= 100_000 else { return }
        player.wrappedValue.moves.append(value)
        drafts[id] = ""
    }
}
