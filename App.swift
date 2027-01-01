import SwiftUI
import AVFoundation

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

extension String {
    // Membuang simbol kartu yang tersimpan di nama
    var withoutSuits: String {
        let suits: Set<Unicode.Scalar> = ["♠", "♥", "♦", "♣", "♤", "♡", "♢", "♧", "🃏", "\u{FE0F}"]
        let kept = String.UnicodeScalarView(unicodeScalars.filter { !suits.contains($0) })
        return String(kept).trimmingCharacters(in: .whitespaces)
    }
}

struct Match: Codable { var date: Date; var winners: [String]; var score: Int }
struct Snapshot { var players: [Player]; var matches: [Match] }
enum Panel: Identifiable { case round, history; var id: Self { self } }

struct Cell: Hashable { var player: Int; var row: Int }

let themeNames = ["Biru", "Hijau felt", "Hitam emas"]
var theme: Int { min(2, max(0, UserDefaults.standard.integer(forKey: "theme"))) }
func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
var felt: Color { [rgb(0.09, 0.24, 0.45), rgb(0.04, 0.28, 0.20), rgb(0.16, 0.14, 0.11)][theme] }
var deep: Color { [rgb(0.04, 0.09, 0.20), rgb(0.02, 0.12, 0.10), rgb(0.04, 0.04, 0.04)][theme] }
var gold: Color { [rgb(0.55, 0.78, 1.00), rgb(0.85, 0.70, 0.38), rgb(0.95, 0.76, 0.30)][theme] }
let ivory = Color(red: 0.96, green: 0.97, blue: 0.99)
let medals = [
    "1": rgb(1.00, 0.82, 0.25),   // emas
    "2": rgb(0.78, 0.82, 0.88),   // perak
    "3": rgb(0.90, 0.58, 0.32),   // perunggu
    "4": rgb(0.45, 0.85, 0.50),   // hijau
    "5": rgb(0.40, 0.75, 1.00),   // biru
    "6": rgb(0.74, 0.60, 1.00),   // ungu
    "7": rgb(1.00, 0.60, 0.80),   // merah muda
    "8": rgb(1.00, 0.45, 0.42)    // merah
]
let crimson = Color(red: 0.78, green: 0.14, blue: 0.20)

struct BoardView: View {
    @State private var players = BoardView.load()
    @State private var cell: Cell?
    @State private var drag = CGSize.zero
    @State private var dragStart = CGSize.zero
    @State private var input = ""
    @AppStorage("calcScale") private var calcScale = 1.0
    @AppStorage("calcMini") private var calcMini = false
    @State private var confirmReset = false

    static func load() -> [Player] {
        if let data = UserDefaults.standard.data(forKey: "board"),
           let saved = try? JSONDecoder().decode([Player].self, from: data) {
            return saved.map { player in
                var clean = player
                clean.name = player.name.withoutSuits
                return clean
            }
        }
        return (1...6).map { Player(name: "P\($0)") }
    }

    @State private var showWinner = false
    @State private var panel: Panel?
    @State private var undoStack: [Snapshot] = []
    @State private var redoStack: [Snapshot] = []
    @State private var roundInput: [UUID: String] = [:]
    @State private var matches = BoardView.loadMatches()
    @AppStorage("theme") private var themeChoice = 0

    var isComplete: Bool {
        return players.allSatisfy { $0.moves.count >= rows && ($0.moves[rows - 1] != nil || $0.marks.contains(rows - 1)) }
    }
    var winners: [Player] { players.filter { rank($0) == "1" } }

    @AppStorage("rowCount") private var rowCount = 15
    var usedRows: Int { players.map { $0.moves.count }.max() ?? 0 }
    var rows: Int { max(rowCount, usedRows) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            actions
            GeometryReader { geo in
                let width = max(84, (geo.size.width - 52) / CGFloat(players.count))
                ScrollView(.horizontal) {
                    VStack(spacing: 0) {
                        header(width)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(0..<rows, id: \.self) { line($0, width) }
                                // ruang agar baris bawah bisa digulir ke atas kalkulator
                                if cell != nil { Color.clear.frame(height: calcMini ? 130 : 440 * CGFloat(calcScale)) }
                            }
                        }
                        footer(width)
                    }
                    .frame(height: geo.size.height)
                }
            }
            .id(themeChoice)
        }
        .foregroundColor(ivory)
        .background(RadialGradient(colors: [felt, deep], center: .center, startRadius: 40, endRadius: 800).ignoresSafeArea())
        .tint(gold)
        .overlay(alignment: .bottom) {
            if cell != nil { calculator }
        }
        .overlay {
            if showWinner {
                WinnerView(names: winners.map { $0.name }.joined(separator: " & "),
                           score: winners.first.map { $0.total($0.moves.count - 1) } ?? 0) {
                    showWinner = false
                }
            }
        }
        .onChange(of: isComplete) { done in
            showWinner = done
            if done { cell = nil; input = "" }
            if done { Fanfare.play() }
        }
        .sheet(item: $panel) { which in
            switch which {
            case .round: roundEditor
            case .history: historyView
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .confirmationDialog("Hapus semua angka?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Hapus angka", role: .destructive) {
                newGame()
            }
        }
        .onChange(of: players.count) { _ in
            cell = nil
            input = ""
        }
        .onChange(of: players) { value in
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "board")
        }
    }

    var toolbar: some View {
        VStack(spacing: 8) {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PAPAN SCOR")
                    .font(.system(.title, design: .serif).bold())
                    .foregroundColor(gold)
                Text("MADE BY CLOUDE Ai / Beta Project Rian").font(.subheadline).opacity(0.7)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Button("Game baru") { confirmReset = true }
                HStack(spacing: 8) {
                    Button { undo() } label: { Image(systemName: "arrow.counterclockwise") }
                        .disabled(undoStack.isEmpty)
                    Button { redo() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(redoStack.isEmpty)
                }
            }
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
        let place = rank(player.wrappedValue)
        return VStack(spacing: 2) {
            Text(place == "1" ? "👑" : " ")
                .font(.title)
                .scaleEffect(place == "1" ? 1 : 0.1)
            Text(place)
                .font(.system(size: 28, weight: .heavy, design: .serif))
                .foregroundColor(place == "1" ? crimson : deep)
            TextField("Nama", text: player.name)
                .font(.headline)
                .textInputAutocapitalization(.characters)
                .foregroundColor(deep)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 8)
        .background(medals[place] ?? ivory)
        .animation(.spring(response: 0.4, dampingFraction: 0.5), value: place)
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
        let this = Cell(player: p, row: row)
        let active = cell == this
        return Text(active && !input.isEmpty ? input : players[p].text(row))
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(marked ? Color.orange : ivory)
            .frame(width: width, height: 44)
            .background(active ? gold.opacity(0.45) : (medals[rank(players[p])]?.opacity(0.16) ?? Color.clear))
            .overlay(Rectangle().fill(gold.opacity(0.18)).frame(width: 1), alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { select(this) }
    }

    func select(_ next: Cell) {
        guard next != cell else { return }
        // tutup keyboard nama jika masih terbuka
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        save()          // simpan ketikan di kotak sebelumnya
        input = ""
        cell = next
    }

    func closeCalculator(saving: Bool) {
        if saving { save() }
        input = ""
        cell = nil
    }

    var quickValues: [Int] { (1...8).map { -$0 } + Array(1...18) }

    // Kalkulator melayang, bisa digeser lewat judulnya
    var calculator: some View {
        VStack(spacing: 8) {
            HStack {
                if let c = cell, c.player < players.count {
                    Text("\(players[c.player].name) · baris \(c.row + 1)").font(.headline)
                }
                Spacer()
                Text(input.isEmpty ? "0" : input)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundColor(gold)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { drag = CGSize(width: dragStart.width + $0.translation.width,
                                           height: dragStart.height + $0.translation.height) }
                .onEnded { _ in dragStart = drag })

            HStack(spacing: 6) {
                key("A−", height: 30) { calcScale = max(0.6, calcScale - 0.1) }
                key("A+", height: 30) { calcScale = min(1.3, calcScale + 0.1) }
                key(calcMini ? "Buka" : "Kecilkan", height: 30) { calcMini.toggle() }
                key("Reset", height: 30) { resetCalculator() }
                key("✕", height: 30) { closeCalculator(saving: false) }
            }

            if !calcMini {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(quickValues, id: \.self) { n in
                    key(n > 0 ? "+\(n)" : "\(n)", height: 32,
                        color: n > 0 ? Color.green.opacity(0.3) : Color.red.opacity(0.35)) {
                        input = n > 0 ? "+\(n)" : "\(n)"
                        closeCalculator(saving: true)
                    }
                }
                key("-×", height: 32, color: Color.orange.opacity(0.55)) { noScore() }
            }

            Divider()

            ForEach([["1", "2", "3", "+"], ["4", "5", "6", "−"], ["7", "8", "9", "⌫"]], id: \.self) { line in
                HStack(spacing: 6) {
                    ForEach(line, id: \.self) { label in
                        key(label) { press(label) }
                    }
                }
            }
            HStack(spacing: 6) {
                key("×") { save(); input = ""; toggleMark() }
                key("0") { press("0") }
                key("Hapus") { clear(); closeCalculator(saving: false) }
                key("OK", color: gold.opacity(0.6)) { closeCalculator(saving: true) }
            }
            }
        }
        .padding(12)
        .frame(maxWidth: 360)
        .background(deep)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(gold, lineWidth: 1.5))
        .shadow(radius: 12)
        .padding(8)
        .scaleEffect(CGFloat(calcScale), anchor: .bottom)
        .offset(drag)
    }

    // Kembalikan posisi dan ukuran bawaan
    func resetCalculator() {
        drag = .zero
        dragStart = .zero
        calcScale = 1
        calcMini = false
    }

    // Tidak punya angka: langsung terisi "– ×" tanpa OK
    func noScore() {
        guard let c = cell, c.player < players.count else { return }
        snapshot()
        pad(c)
        players[c.player].moves[c.row] = nil
        players[c.player].marks.insert(c.row)
        closeCalculator(saving: false)
    }

    func key(_ label: String, height: CGFloat = 40, color: Color = Color.white.opacity(0.12),
             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: height)
                .background(color)
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    func press(_ label: String) {
        var sign = input.hasPrefix("+") || input.hasPrefix("-") ? String(input.prefix(1)) : ""
        var digits = String(input.dropFirst(sign.count))
        switch label {
        case "+": sign = "+"
        case "−": sign = "-"
        case "⌫":
            if digits.isEmpty { sign = "" } else { digits.removeLast() }
        default:
            if digits.count < 6 { digits += label }
        }
        input = sign + digits
    }

    // Tombol cepat: -1 sampai -8 dan +1 sampai +18
    func quickScores(_ pick: @escaping (String) -> Void) -> some View {
        VStack(spacing: 6) {
            scoreRow((1...8).map { "-\($0)" }, pick)
            scoreRow((1...18).map { "+\($0)" }, pick)
        }
    }

    func scoreRow(_ values: [String], _ pick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(values, id: \.self) { value in
                    Button { pick(value) } label: {
                        Text(value).monospacedDigit().frame(minWidth: 26)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal)
        }
    }

    func footer(_ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("Total").font(.footnote.bold()).frame(width: 52)
            ForEach(players) { player in
                Text("\(player.total(player.moves.count - 1))")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .frame(width: width - 8, height: 42)
                    .background(medals[rank(player)] ?? ivory)
                    .cornerRadius(8)
                    .padding(.horizontal, 4)
            }
        }
        .foregroundColor(deep)
        .padding(.vertical, 6)
        .background(gold)
        .cornerRadius(12)
    }

    func pad(_ c: Cell) {
        while players[c.player].moves.count <= c.row { players[c.player].moves.append(nil) }
    }

    func save() {
        let text = input.replacingOccurrences(of: " ", with: "")
        guard let c = cell, c.player < players.count, let value = Int(text), abs(value) <= 100_000 else { return }
        snapshot()
        pad(c)
        if players[c.player].moves[c.row] == nil { players[c.player].marks.remove(c.row) }
        let relative = text.hasPrefix("+") || text.hasPrefix("-")
        let before = players[c.player].total(c.row - 1)
        players[c.player].moves[c.row] = relative ? value : value - before
    }

    func toggleMark() {
        guard let c = cell else { return }
        snapshot()
        pad(c)
        players[c.player].marks.formSymmetricDifference([c.row])
    }

    func clear() {
        guard let c = cell, c.row < players[c.player].moves.count else { return }
        snapshot()
        players[c.player].moves[c.row] = nil
        players[c.player].marks.remove(c.row)
        while let last = players[c.player].moves.last, last == nil {
            players[c.player].moves.removeLast()
        }
    }
}

extension BoardView {
    static func loadMatches() -> [Match] {
        guard let data = UserDefaults.standard.data(forKey: "matches") else { return [] }
        let saved = (try? JSONDecoder().decode([Match].self, from: data)) ?? []
        return saved.map { Match(date: $0.date, winners: $0.winners.map { $0.withoutSuits }, score: $0.score) }
    }
    func storeMatches() {
        UserDefaults.standard.set(try? JSONEncoder().encode(matches), forKey: "matches")
    }
    func snapshot() {
        redoStack = []
        undoStack.append(Snapshot(players: players, matches: matches))
        if undoStack.count > 50 { undoStack.removeFirst() }
    }
    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(Snapshot(players: players, matches: matches))
        restore(last)
    }
    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(players: players, matches: matches))
        restore(next)
    }
    func restore(_ shot: Snapshot) {
        players = shot.players
        matches = shot.matches
        storeMatches()
    }
    func newGame() {
        input = ""
        cell = nil
        snapshot()
        if let first = winners.first, rank(first) == "1" {
            let score = first.total(first.moves.count - 1)
            matches.insert(Match(date: Date(), winners: winners.map { $0.name }, score: score), at: 0)
            storeMatches()
        }
        for i in players.indices { players[i].moves = []; players[i].marks = [] }
    }

    var actions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Button("Isi ronde") { roundInput = [:]; panel = .round }
                    .buttonStyle(.borderedProminent)
                Button("Riwayat") { panel = .history }
                Button("Reset kalkulasi") { resetCalculator() }
                Picker("Tema", selection: $themeChoice) {
                    ForEach(0..<3, id: \.self) { Text(themeNames[$0]).tag($0) }
                }
            }
            .buttonStyle(.bordered)
            .padding(.horizontal)
        }
        .padding(.bottom, 8)
    }

    var roundEditor: some View {
        NavigationStack {
            List(players) { player in
                VStack(spacing: 8) {
                    HStack {
                        Text(player.name).bold()
                        Spacer()
                        Text("\(player.total(player.moves.count - 1))").foregroundColor(.secondary)
                        TextField("0", text: Binding(
                            get: { roundInput[player.id] ?? "" },
                            set: { roundInput[player.id] = $0 }))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    quickScores { roundInput[player.id] = $0 }
                }
            }
            .navigationTitle("Ronde \(usedRows + 1)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { panel = nil } }
                ToolbarItem(placement: .confirmationAction) { Button("Simpan") { saveRound() } }
            }
        }
    }

    func saveRound() {
        snapshot()
        let row = usedRows
        for i in players.indices {
            while players[i].moves.count < row { players[i].moves.append(nil) }
            let text = (roundInput[players[i].id] ?? "").replacingOccurrences(of: " ", with: "")
            let value = Int(text) ?? 0
            players[i].moves.append(min(100_000, max(-100_000, value)))
        }
        panel = nil
    }

    var historyView: some View {
        let names = matches.flatMap { $0.winners }
        let wins = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        let table = wins.sorted { $0.value > $1.value }
        return NavigationStack {
            List {
                Section("Klasemen kemenangan") {
                    ForEach(table, id: \.key) { item in
                        HStack { Text(item.key); Spacer(); Text("\(item.value)×").bold() }
                    }
                }
                Section("Riwayat") {
                    ForEach(Array(matches.enumerated()), id: \.offset) { _, match in
                        VStack(alignment: .leading) {
                            Text("\(match.winners.joined(separator: " & ")) – \(match.score)")
                            Text(match.date, style: .date).font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Riwayat")
            .toolbar { Button("Tutup") { panel = nil } }
        }
    }
}

struct WinnerView: View {
    let names: String
    let score: Int
    let close: () -> Void
    @State private var go = false
    @State private var pieces = (0..<80).map { _ in
        (x: Double.random(in: 0...1), delay: Double.random(in: 0...1.5), color: Int.random(in: 0...3))
    }
    let colors: [Color] = [.yellow, .red, .cyan, .white]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.75)
                ForEach(pieces.indices, id: \.self) { i in
                    Rectangle()
                        .fill(colors[pieces[i].color])
                        .frame(width: 9, height: 15)
                        .rotationEffect(.degrees(go ? 720 : 0))
                        .position(x: geo.size.width * pieces[i].x, y: go ? geo.size.height + 30 : -30)
                        .animation(.linear(duration: 2.8).delay(pieces[i].delay)
                            .repeatForever(autoreverses: false), value: go)
                }
                VStack(spacing: 12) {
                    Text("🏆").font(.system(size: 90))
                    Text("JUARA 1").font(.title2.bold()).foregroundColor(gold)
                    Text(names).font(.system(size: 44, weight: .heavy, design: .serif))
                        .multilineTextAlignment(.center)
                    Text("\(score)").font(.system(size: 60, weight: .heavy, design: .rounded))
                    Button("Tutup", action: close).buttonStyle(.borderedProminent)
                }
                .foregroundColor(ivory)
                .padding(32)
                .background(deep)
                .cornerRadius(24)
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(gold, lineWidth: 2))
                .scaleEffect(go ? 1 : 0.3)
                .animation(.spring(response: 0.5, dampingFraction: 0.5), value: go)
            }
        }
        .ignoresSafeArea()
        .onAppear { go = true }
    }
}

// Suara kemenangan dibuat lewat kode, tanpa file audio
enum Fanfare {
    static var player: AVAudioPlayer?

    static func play() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        player = try? AVAudioPlayer(data: wav())
        player?.play()
    }

    static func wav() -> Data {
        let rate = 22050
        let notes: [(Double, Double)] = [(523.25, 0.15), (659.25, 0.15), (783.99, 0.15),
                                         (1046.5, 0.35), (783.99, 0.15), (1046.5, 0.8)]
        var samples: [Int16] = []
        for (freq, length) in notes {
            let count = Int(Double(rate) * length)
            for n in 0..<count {
                let t = Double(n) / Double(rate)
                let fade = min(1.0, t * 100) * (1.0 - Double(n) / Double(count))
                let wave = sin(2 * Double.pi * freq * t) + 0.3 * sin(4 * Double.pi * freq * t)
                samples.append(Int16(wave * fade * 20000))
            }
        }
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + samples.count * 2); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        text("data"); u32(samples.count * 2)
        for sample in samples {
            withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}
