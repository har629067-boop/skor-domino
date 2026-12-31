import SwiftUI

@main
struct DominoApp: App {
    var body: some Scene {
        WindowGroup { BoardView().preferredColorScheme(.dark) }
    }
}

struct Player: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var tag = ""                 // angka kecil di atas nama
    var moves: [Int?] = []       // perubahan per baris
    var marks: Set<Int> = []     // baris bertanda x

    func total(_ row: Int) -> Int {
        moves.prefix(row + 1).compactMap { $0 }.reduce(0, +)
    }
    func text(_ row: Int) -> String {
        guard row < moves.count else { return "" }
        let value = moves[row] == nil ? "–" : "\(total(row))"
        return marks.contains(row) ? value + " ×" : value
    }
}

struct Cell { var player: Int; var row: Int }

let felt = Color(red: 0.09, green: 0.24, blue: 0.45)
let deep = Color(red: 0.04, green: 0.09, blue: 0.20)
let ivory = Color(red: 0.96, green: 0.97, blue: 0.99)
let gold = Color(red: 0.55, green: 0.78, blue: 1.00)
let crimson = Color(red: 0.78, green: 0.14, blue: 0.20)
let suits = ["\u{2660}\u{FE0E}", "\u{2665}\u{FE0E}", "\u{2663}\u{FE0E}", "\u{2666}\u{FE0E}"]

struct BoardView: View {
    @State private var players = BoardView.load()
    @State private var cell: Cell?
    @State private var input = ""
    @State private var confirmReset = false

    static func load() -> [Player] {
        if let data = UserDefaults.standard.data(forKey: "board"),
           let saved = try? JSONDecoder().decode([Player].self, from: data) {
            return saved
        }
        return (1...6).map { Player(name: "P\($0)") }
    }

    @AppStorage("rowCount") private var rowCount = 15
    var usedRows: Int { players.map { $0.moves.count }.max() ?? 0 }
    var rows: Int { max(rowCount, usedRows) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            GeometryReader { geo in
                let width = max(84, (geo.size.width - 52) / CGFloat(players.count))
                ScrollView(.horizontal) {
                    VStack(spacing: 0) {
                        header(width)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(0..<rows, id: \.self) { line($0, width) }
                            }
                        }
                        footer(width)
                    }
                    .frame(height: geo.size.height)
                }
            }
        }
        .foregroundColor(ivory)
        .background(RadialGradient(colors: [felt, deep], center: .center, startRadius: 40, endRadius: 800).ignoresSafeArea())
        .tint(gold)
        .alert(title, isPresented: Binding(get: { cell != nil }, set: { if !$0 { cell = nil } })) {
            TextField("25, +5, atau -3", text: $input)
                .keyboardType(.numbersAndPunctuation)
            Button("Simpan") { save() }
            Button("Tanda ×") { toggleMark() }
            Button("Kosongkan", role: .destructive) { clear() }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Angka biasa = total baris ini. +/- = tambah atau kurang.")
        }
        .confirmationDialog("Hapus semua angka?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Hapus angka", role: .destructive) {
                for i in players.indices { players[i].moves = []; players[i].marks = [] }
            }
        }
        .onChange(of: players) { value in
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "board")
        }
    }

    var toolbar: some View {
        VStack(spacing: 8) {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tris Yongka Joker")
                    .font(.system(.title, design: .serif).bold())
                    .foregroundColor(gold)
                Text("Papan skor").font(.subheadline).opacity(0.7)
            }
            Spacer()
            Button("Game baru") { confirmReset = true }
                .buttonStyle(.bordered)
        }
        HStack(spacing: 24) {
            Stepper("\(players.count) pemain", onIncrement: {
                if players.count < 8 { players.append(Player(name: "P\(players.count + 1)")) }
            }, onDecrement: {
                if players.count > 2 { players.removeLast() }
            })
            .fixedSize()
            Stepper("\(rows) baris", onIncrement: {
                if rows < 100 { rowCount = rows + 1 }
            }, onDecrement: {
                if rows > max(5, usedRows) { rowCount = rows - 1 }
            })
            .fixedSize()
            Spacer()
        }
        }
        .padding()
    }

    func header(_ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 52, height: 1)
            ForEach($players) { $player in
                playerCard($player).frame(width: width)
            }
        }
        .padding(.bottom, 10)
    }

    func playerCard(_ player: Binding<Player>) -> some View {
        let i = players.firstIndex { $0.id == player.wrappedValue.id } ?? 0
        let suit = suits[i % 4]
        let color = i % 2 == 1 ? crimson : deep
        let place = rank(player.wrappedValue)
        return VStack(spacing: 2) {
            Text(place)
                .font(.system(size: 28, weight: .heavy, design: .serif))
                .foregroundColor(place == "1" ? crimson : deep)
            Text(suit).font(.title2).foregroundColor(color)
            TextField("Nama", text: player.name)
                .font(.headline)
                .textInputAutocapitalization(.characters)
                .foregroundColor(deep)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 8)
        .background(place == "1" ? gold : ivory)
        .environment(\.colorScheme, .light)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(gold, lineWidth: 1.5))
        .padding(.horizontal, 4)
    }

    // Peringkat: total tertinggi = 1, total sama = peringkat sama
    func rank(_ player: Player) -> String {
        if players.allSatisfy({ $0.moves.isEmpty }) { return "–" }
        let mine = player.total(player.moves.count - 1)
        let higher = players.filter { $0.total($0.moves.count - 1) > mine }.count
        return "\(higher + 1)"
    }

    func line(_ row: Int, _ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("\(row + 1)")
                .font(.footnote)
                .foregroundColor(gold)
                .frame(width: 52)
            ForEach(players.indices, id: \.self) { p in
                scoreCell(p, row, width)
            }
        }
        .frame(height: 44)
        .background(Color.white.opacity(row % 2 == 0 ? 0.06 : 0))
    }

    func scoreCell(_ p: Int, _ row: Int, _ width: CGFloat) -> some View {
        let marked = players[p].marks.contains(row)
        return Button {
            input = ""
            cell = Cell(player: p, row: row)
        } label: {
            Text(players[p].text(row))
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(marked ? Color.orange : ivory)
                .frame(width: width, height: 44)
                .contentShape(Rectangle())
                .overlay(Rectangle().fill(gold.opacity(0.18)).frame(width: 1), alignment: .leading)
        }
    }

    func footer(_ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("Total").font(.footnote.bold()).frame(width: 52)
            ForEach(players) { player in
                Text("\(player.total(player.moves.count - 1))")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .frame(width: width)
            }
        }
        .foregroundColor(deep)
        .padding(.vertical, 10)
        .background(gold)
        .cornerRadius(12)
    }

    var title: String {
        guard let c = cell, c.player < players.count else { return "" }
        return "\(players[c.player].name), baris \(c.row + 1)"
    }

    func pad(_ c: Cell) {
        while players[c.player].moves.count <= c.row { players[c.player].moves.append(nil) }
    }

    func save() {
        let text = input.replacingOccurrences(of: " ", with: "")
        guard let c = cell, let value = Int(text), abs(value) <= 100_000 else { return }
        pad(c)
        let relative = text.hasPrefix("+") || text.hasPrefix("-")
        let before = players[c.player].total(c.row - 1)
        players[c.player].moves[c.row] = relative ? value : value - before
    }

    func toggleMark() {
        guard let c = cell else { return }
        pad(c)
        players[c.player].marks.formSymmetricDifference([c.row])
    }

    func clear() {
        guard let c = cell, c.row < players[c.player].moves.count else { return }
        players[c.player].moves[c.row] = nil
        players[c.player].marks.remove(c.row)
        while let last = players[c.player].moves.last, last == nil {
            players[c.player].moves.removeLast()
        }
    }
}
