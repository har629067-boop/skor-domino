import SwiftUI

@main
struct DominoApp: App {
    var body: some Scene {
        WindowGroup { BoardView().preferredColorScheme(.light) }
    }
}

struct Player: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var tag = ""                 // angka kecil di atas nama
    var moves: [Int?] = []       // perubahan per baris
    var marks: Set<Int> = []     // baris bertanda x

    func total(_ row: Int) -> Int {
        if row < 0 { return 0 }
        moves.prefix(row + 1).compactMap { $0 }.reduce(0, +)
    }
    func text(_ row: Int) -> String {
        guard row < moves.count else { return "" }
        let value = moves[row] == nil ? "–" : "\(total(row))"
        return marks.contains(row) ? value + " ×" : value
    }
}

struct Cell { var player: Int; var row: Int }

let paper = Color(red: 0.99, green: 0.98, blue: 0.95)
let ink = Color(red: 0.09, green: 0.13, blue: 0.24)
let rule = Color(red: 0.55, green: 0.70, blue: 0.88)
let margin = Color(red: 0.82, green: 0.30, blue: 0.30)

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

    var rows: Int { max(15, (players.map { $0.moves.count }.max() ?? 0) + 3) }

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
                    }
                    .frame(height: geo.size.height)
                }
            }
        }
        .foregroundColor(ink)
        .background(paper.ignoresSafeArea())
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
        HStack(spacing: 16) {
            Text("Skor Domino").font(.title2.bold())
            Spacer()
            Stepper("\(players.count) pemain", onIncrement: {
                if players.count < 8 { players.append(Player(name: "P\(players.count + 1)")) }
            }, onDecrement: {
                if players.count > 2 { players.removeLast() }
            })
            .fixedSize()
            Button("Baru") { confirmReset = true }.foregroundColor(margin)
        }
        .padding()
    }

    func header(_ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 52, height: 1)
            ForEach($players) { $player in
                VStack(spacing: 4) {
                    TextField("–", text: $player.tag).font(.title3)
                    TextField("Nama", text: $player.name).font(.title3.bold())
                        .textInputAutocapitalization(.characters)
                }
                .multilineTextAlignment(.center)
                .frame(width: width)
            }
        }
        .padding(.bottom, 8)
        .overlay(Rectangle().fill(ink).frame(height: 2), alignment: .bottom)
    }

    func line(_ row: Int, _ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("\(row + 1)")
                .font(.subheadline)
                .frame(width: 36, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(margin.opacity(0.6)))
                .frame(width: 50)
            Rectangle().fill(margin).frame(width: 2)
            ForEach(players.indices, id: \.self) { p in
                Button {
                    input = ""
                    cell = Cell(player: p, row: row)
                } label: {
                    Text(players[p].text(row))
                        .font(.system(size: 24, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .frame(width: width, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .frame(height: 44)
        .overlay(Rectangle().fill(rule).frame(height: 1), alignment: .bottom)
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
