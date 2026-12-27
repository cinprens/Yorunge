import SwiftUI

/// Saved tools always run through FactoryRecipe. Data and code stay plain text
/// in the view, including error messages and the two verification examples.
struct FactoryToolView: View {
    let tool: LocalTool
    let recipe: FactoryRecipe
    let input: String
    let remove: () -> Void
    @EnvironmentObject private var s: Studio
    @EnvironmentObject private var kitchen: ToolKitchen
    @FocusState private var focused: Int?
    @State private var values: [String]
    @State private var result: String?
    @State private var issue: String?
    @State private var copied = false
    @State private var inspecting = false
    @State private var confirming = false
    @State private var worker: Task<Void, Never>?
    @State private var testing = false
    @State private var checkedAgain:Int?
    @State private var testIssue: String?

    init(tool: LocalTool, recipe: FactoryRecipe, input: String, remove: @escaping () -> Void) {
        self.tool = tool
        self.recipe = recipe
        self.input = input
        self.remove = remove
        _values = State(initialValue: Array(repeating: "", count: recipe.labels.count))
    }

    private var locked: Bool { s.active || kitchen.busy }
    private var running: Bool { worker != nil && !testing }

    private func cancel() {
        worker?.cancel()
        worker = nil
        testing = false
    }

    private func resetResult() {
        if running { cancel() }
        result = nil
        issue = nil
        copied = false
    }

    private func clear() {
        resetResult()
        values = Array(repeating: "", count: recipe.labels.count)
        focused = 0
    }

    private func load(_ text: String) {
        cancel()
        resetResult()
        do {
            values = try recipe.arguments(text)
            execute()
        } catch {
            values = Array(repeating: "", count: recipe.labels.count)
            issue = error.localizedDescription
        }
    }

    private func execute() {
        guard !testing else { return }
        resetResult()
        let args = values
        worker = Task { @MainActor in
            do {
                let output = try await recipe.run(args)
                guard !Task.isCancelled else { return }
                result = output
            } catch {
                guard !Task.isCancelled else { return }
                issue = error.localizedDescription
            }
            worker = nil
        }
    }

    private func verify() {
        guard worker == nil else { return }
        testing = true
        checkedAgain = nil
        worker = Task { @MainActor in
            do {
                let count=try await ToolQuality.verify(recipe)
                guard !Task.isCancelled else { return }
                testIssue = nil
                checkedAgain = count
            } catch {
                guard !Task.isCancelled else { return }
                testIssue = error.localizedDescription
            }
            testing = false
            worker = nil
        }
    }

    private var header: some View {
        let favorite = s.localTools.favorites.contains(tool.id)
        let action = favorite ? "Favorilerden çıkar" : "Favorilere ekle"
        return HStack(spacing: 12) {
            Image(systemName: "hammer.fill").font(.system(size: 19)).foregroundStyle(Color.lilac)
                .frame(width: 42, height: 42).surface(.lilac.opacity(0.10), 12, edge: .lilac.opacity(0.15))
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: tool.name).font(.system(size: 18, weight: .semibold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Label("Çevrimdışı", systemImage: "lock.fill").foregroundStyle(Color.faint)
                    if testing {
                        Label("Testler çalışıyor", systemImage: "hourglass").foregroundStyle(Color.lilac)
                    } else if testIssue != nil || recipe.audit?.issue != nil {
                        Label("Test başarısız", systemImage: "exclamationmark.triangle").foregroundStyle(Color.peach)
                    } else {
                        Label(recipe.testLabel, systemImage: "checkmark.seal.fill").foregroundStyle(Color.sea)
                    }
                }.font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 4)
            Button { s.localTools.toggleFavorite(tool.id) } label: {
                Image(systemName: favorite ? "star.fill" : "star").frame(width: 30, height: 30)
                    .foregroundStyle(favorite ? Color.peach : Color.faint)
            }.buttonStyle(Action()).accessibilityLabel(action).help(action)
        }.padding(.horizontal, 22).padding(.vertical, 14)
    }

    private func field(_ index: Int, example: String) -> some View {
        let binding = Binding<String>(get: { values[index] }, set: { newValue in
            guard values[index] != newValue else { return }
            resetResult()
            values[index] = newValue
        })
        let label = recipe.labels[index]
        return VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: label).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
            TextField("", text: binding, prompt: Text(verbatim: example).foregroundColor(.faint), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(recipe.labels.count == 1 ? 3...9 : 1...6)
                .focused($focused, equals: index).accessibilityLabel(Text(verbatim: label))
                .padding(.horizontal, 12).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                .surface(.field, 10, edge: focused == index ? .sea.opacity(0.65) : .rule)
        }
    }

    private var form: some View {
        let examples = recipe.tests.first.flatMap { try? recipe.arguments($0.input) } ?? []
        let columns = values.count == 3 || values.count == 6
            ? [GridItem(.adaptive(minimum: 196), spacing: 14, alignment: .top)]
            : Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: min(2, values.count))
        return VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: recipe.summary).foregroundStyle(Color.faint).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(recipe.labels.indices, id: \.self) { i in
                    field(i, example: examples.indices.contains(i) ? String(examples[i].prefix(80)) : "")
                }
            }
            HStack(spacing: 7) {
                Button { execute() } label: {
                    Label("Çalıştır", systemImage: "play.fill").fontWeight(.semibold)
                        .foregroundStyle(Color.ink).padding(.horizontal, 16).frame(height: 36)
                }.buttonStyle(Action(filled: true)).keyboardShortcut(.return, modifiers: .command)
                    .disabled(worker != nil).opacity(worker == nil ? 1 : 0.55).help("Çalıştır  ⌘↩")
                ForEach(recipe.tests.indices, id: \.self) { i in
                    Button { load(recipe.tests[i].input) } label: {
                        Text("Örnek \(i + 1)").padding(.horizontal, 10).frame(height: 34)
                            .foregroundStyle(Color.lilac).surface(.lilac.opacity(0.08), 10)
                    }.buttonStyle(Action()).disabled(testing).help("Örneği yükle ve çalıştır")
                }
                Spacer(minLength: 0)
                Button { clear() } label: {
                    Text("Temizle").foregroundStyle(Color.faint).padding(.horizontal, 8).frame(height: 34)
                }.buttonStyle(Action())
            }
        }
    }

    private var resultPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("SONUÇ").smallTitle()
                Spacer()
                if let result {
                    Button { clip(result); copied = true } label: {
                        Label(copied ? "Kopyalandı" : "Kopyala", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.sea)
                            .padding(.horizontal, 8).frame(height: 26)
                    }.buttonStyle(Action())
                }
            }.frame(height: 26)
            if running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Bu Mac’te çalışıyor…").foregroundStyle(Color.faint)
                }
            } else if let issue {
                Text(verbatim: issue).foregroundStyle(Color.peach).fixedSize(horizontal: false, vertical: true)
            } else if let result {
                let short = result.count <= 32 && !result.contains("\n")
                Text(verbatim: result).font(short ? .system(size: 23, weight: .semibold, design: .rounded) : .system(size: 14, design: .monospaced))
                    .foregroundStyle(short ? Color.sea : Color.bright).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } else {
                Text("Alanları doldur veya bir örnek seç.").foregroundStyle(Color.faint)
            }
        }.frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
            .padding(16).surface(.surface, 13, edge: issue == nil ? .sea.opacity(0.18) : .peach.opacity(0.35))
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Button { inspecting.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: inspecting ? "chevron.down" : "chevron.right").font(.caption2)
                        Label("Kod ve testler", systemImage: "chevron.left.forwardslash.chevron.right")
                    }.fontWeight(.medium).foregroundStyle(Color.lilac).padding(.horizontal, 8).frame(height: 32)
                }.buttonStyle(Action())
                Spacer()
                Button { confirming = true } label: {
                    Label("Aracı kaldır", systemImage: "trash").font(.system(size: 12))
                        .foregroundStyle(Color.faint).padding(.horizontal, 8).frame(height: 32)
                }.buttonStyle(Action()).disabled(locked).opacity(locked ? 0.45 : 1)
            }
            if inspecting {
                Text("JAVASCRIPT").smallTitle()
                Text(verbatim: recipe.code).font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading).surface(.rail, 11, edge: .rule)
                HStack {
                    Text("TESTLER").smallTitle()
                    Spacer()
                    if testing { ProgressView().controlSize(.small) }
                    Button { verify() } label: {
                        Label("Yeniden test et", systemImage: "arrow.clockwise")
                            .foregroundStyle(Color.sea).padding(.horizontal, 9).frame(height: 30)
                    }.buttonStyle(Action()).disabled(worker != nil)
                }
                if let audit=recipe.audit {
                    Label(audit.issue ?? ((audit.repaired ? "Düzeltildi · ":"")+recipe.testLabel+" · "+audit.updated.formatted(date:.abbreviated,time:.shortened)),
                          systemImage:audit.issue==nil ? "checkmark.shield":"exclamationmark.triangle")
                        .foregroundStyle(audit.issue==nil ? Color.sea:Color.peach)
                    Text("Kayıtlı örneklere ek olarak tekrar, eksik girdi ve sınır kontrolleri çalışır. Tanınan hesaplarda sonuç ayrıca bağımsız hesaplanır.")
                        .font(.system(size:12)).foregroundStyle(Color.faint).fixedSize(horizontal:false,vertical:true)
                }
                if !testing, let testIssue {
                    Text(verbatim: testIssue).foregroundStyle(Color.peach)
                } else if let checkedAgain {
                    Text("\(checkedAgain) test yeniden geçti.").foregroundStyle(Color.sea)
                }
                ForEach(recipe.allTests.indices, id: \.self) { i in
                    let check = recipe.allTests[i]
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)").font(.caption.bold()).foregroundStyle(Color.lilac)
                            .frame(width: 22, height: 22).surface(.lilac.opacity(0.10), 6)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Girdi").foregroundStyle(Color.faint)
                            Text(verbatim: check.input).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Beklenen sonuç").foregroundStyle(Color.faint)
                            Text(verbatim: check.expected).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        .padding(12).surface(.rail, 11, edge: .rule)
                }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    form
                    resultPanel
                    inspector
                }.frame(maxWidth: 780, alignment: .leading).padding(22).frame(maxWidth: .infinity)
            }
        }
        .onAppear { if !input.isEmpty { load(input) } }
        .onChange(of:recipe.code) {_,_ in
            cancel()
            resetResult()
            checkedAgain=nil
            testIssue=nil
            if values.allSatisfy({!$0.isEmpty}) {execute()}
        }
        .onDisappear { cancel() }
        .alert("Araç kaldırılsın mı?", isPresented: $confirming) {
            Button("Vazgeç", role: .cancel) {}
            Button("Kaldır", role: .destructive) {
                guard !locked else { return }
                cancel()
                remove()
            }
        } message: {
            Text(verbatim: "“\(tool.name)” araç listesinden silinecek. Bu işlem geri alınamaz.")
        }
    }
}
