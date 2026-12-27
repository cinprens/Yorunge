import Foundation

@main @MainActor struct PerformanceStoreTests {
    static let fm = FileManager.default

    static func row(age:Double = 0) -> PerformanceSample {
        let tool = PerformanceCounts(done:1,timed:1,seconds:0.3)
        let helper = PerformanceHelper(role:.qa,reviewOf:.developer,outcome:.completed,seconds:1,reads:1)
        return PerformanceSample(date:Date().addingTimeInterval(-age),route:.evrenAgent,
            outcome:.completed,elapsed:2,first:0.2,tokens:50,thinking:.balanced,
            approvalWait:0.1,manual:1,requests:2,tools:[.read_file:tool],helpers:[helper])
    }

    static func waitForStore(_ store:PerformanceStore) async throws {
        for _ in 0..<300 {
            if !store.busy {return}
            try await Task.sleep(for:.milliseconds(10))
        }
        preconditionFailure("Measurement destination did not settle")
    }

    static func destinations(_ root:URL) async throws {
        // Synthetic mount names only. Never access a real share from this suite.
        func binding(_ source:String) -> Data? {
            PerformanceVolume.binding(type:"smbfs", location:"/Volumes/Test", source:source)
        }
        let share = binding("//guest@demo/share")
        precondition(share != nil && share == binding("//other@DEMO/share"))
        precondition(share != binding("//guest@demo/other") && share != binding("//other/share"))
        precondition(binding("//guest@demo") == nil)
        let suite = "local.yorunge.test.metrics." + UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        let secondPrefs = UserDefaults(suiteName:suite + ".other")!
        defer {
            prefs.removePersistentDomain(forName:suite)
            secondPrefs.removePersistentDomain(forName:suite + ".other")
        }
        let local = root.appendingPathComponent("Default",isDirectory:true)
        let chosen = root.appendingPathComponent("Shared",isDirectory:true)
        let lost = root.appendingPathComponent("Disconnected",isDirectory:true)
        let store = PerformanceStore(directory:local,defaults:prefs)
        precondition(store.needsSetup && !store.enabled)
        store.setEnabled(true)
        store.record(row())
        store.clear()
        store.flush()
        precondition(!fm.fileExists(atPath:local.path))
        store.selectFolder(chosen)
        try await waitForStore(store)
        precondition(!store.issue.isEmpty && !store.enabled && !fm.fileExists(atPath:chosen.path))
        try fm.createDirectory(at:chosen,withIntermediateDirectories:true)
        store.useDefaultFolder()
        precondition(store.enabled && !store.needsSetup && !store.isCustom)
        let first = row()
        store.record(first)
        store.setEnabled(false)
        let history = local.appendingPathComponent("metrics.json")
        let untouched = try Data(contentsOf:history)
        // A pre-existing file must not opt a fresh profile into recording.
        let fresh = PerformanceStore(directory:local,defaults:secondPrefs)
        precondition(fresh.needsSetup && !fresh.enabled && fresh.samples.isEmpty)
        fresh.record(row())
        fresh.flush()
        let afterDecline = try Data(contentsOf:history)
        precondition(untouched == afterDecline)
        store.selectFolder(chosen)
        try await waitForStore(store)
        precondition(store.enabled && store.issue.isEmpty && store.samples.isEmpty && store.isCustom)
        let remote = row()
        store.record(remote)
        store.setEnabled(false)
        try await waitForStore(store)
        let recovered = PerformanceStore(directory:local,defaults:prefs)
        try await waitForStore(recovered)
        precondition(!recovered.enabled && recovered.isCustom && recovered.samples == [remote])
        let leaf = chosen.appendingPathComponent("Yorunge-Telemetri",isDirectory:true)
        let names = try fm.contentsOfDirectory(atPath:leaf.path)
        precondition(names.count == 1 && names[0].hasSuffix(".json"))
        let raw = try Data(contentsOf:leaf.appendingPathComponent(names[0]))
        precondition(!String(decoding:raw,as:UTF8.self).contains(chosen.path))
        let targetKey = "local.yorunge.performance.target.v1"
        let choice = prefs.data(forKey:targetKey)!
        var mismatch = try JSONSerialization.jsonObject(with:choice) as! [String:Any]
        mismatch["binding"] = share!.base64EncodedString()
        prefs.set(try JSONSerialization.data(withJSONObject:mismatch), forKey:targetKey)
        let wrongMount = PerformanceStore(directory:local,defaults:prefs)
        try await waitForStore(wrongMount)
        precondition(wrongMount.isCustom && !wrongMount.enabled && !wrongMount.issue.isEmpty && wrongMount.samples.isEmpty)
        wrongMount.clear()
        try await waitForStore(wrongMount)
        let protected = try Data(contentsOf:leaf.appendingPathComponent(names[0]))
        precondition(protected == raw)
        prefs.set(choice, forKey:targetKey)
        let separate = PerformanceStore(directory:root.appendingPathComponent("User2"),defaults:secondPrefs)
        separate.selectFolder(chosen)
        try await waitForStore(separate)
        precondition(separate.samples.isEmpty && separate.enabled)
        let last = row()
        separate.record(last)
        separate.finishPendingWrites()
        let restarted = PerformanceStore(directory:root.appendingPathComponent("User2"),defaults:secondPrefs)
        try await waitForStore(restarted)
        precondition(restarted.samples == [last])
        try await waitForStore(separate)
        let independent = try Data(contentsOf:leaf.appendingPathComponent(names[0]))
        precondition(independent == raw)
        recovered.useDefaultFolder()
        precondition(!recovered.enabled && recovered.samples == [first])
        recovered.selectFolder(chosen)
        try await waitForStore(recovered)
        precondition(!recovered.enabled && recovered.samples == [remote])
        try fm.moveItem(at:chosen,to:lost)
        let disconnected = PerformanceStore(directory:local,defaults:prefs)
        try await waitForStore(disconnected)
        precondition(disconnected.isCustom && !disconnected.enabled && !disconnected.issue.isEmpty)
        precondition(!disconnected.canClear)
        disconnected.record(row())
        disconnected.flush()
        precondition(!fm.fileExists(atPath:chosen.path))
        let other = try Data(contentsOf:history)
        precondition(untouched == other)
        try fm.createSymbolicLink(at:chosen,withDestinationURL:lost)
        disconnected.retry()
        try await waitForStore(disconnected)
        precondition(!disconnected.issue.isEmpty && !disconnected.enabled)
        try fm.removeItem(at:chosen)
        try fm.moveItem(at:lost,to:chosen)
        disconnected.retry()
        try await waitForStore(disconnected)
        precondition(disconnected.issue.isEmpty && !disconnected.enabled && disconnected.samples == [remote])
        disconnected.clear()
        try await waitForStore(disconnected)
        let clean = PerformanceStore(directory:local,defaults:prefs)
        try await waitForStore(clean)
        precondition(clean.issue.isEmpty && !clean.enabled && clean.samples.isEmpty)
        let remain = try Data(contentsOf:history)
        precondition(remain == untouched)
        print("OK first-use choice, private custom folder, per-user isolation, reconnect, no fallback and independent pause")
    }

    static func main() async throws {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
        let directory = root.appendingPathComponent("Yörünge/Performans", isDirectory:true)
        let file = directory.appendingPathComponent("metrics.json")
        defer {try? fm.removeItem(at:root)}

        let store = PerformanceStore(directory:directory)
        precondition(store.enabled && store.samples.isEmpty && store.issue.isEmpty)
        var invalid = row()
        invalid.tokens = -1
        store.record(invalid)
        store.record(row(age:31*86400))
        store.record(row(age:-500))
        store.flush()
        precondition(store.samples.isEmpty && !fm.fileExists(atPath:root.path))

        let a = row(age:30), b = row()
        for sample in [b,a,a,b] {store.record(sample)}
        precondition(store.samples == [a,b])
        let before = store.generation
        store.setEnabled(false)
        precondition(before != store.generation)
        store.record(row())
        store.flush()
        let paused = PerformanceStore(directory:directory)
        precondition(!paused.enabled && paused.samples == [a,b] && paused.issue.isEmpty)
        let permissions = try [directory,file].map {try fm.attributesOfItem(atPath:$0.path)[.posixPermissions] as? Int}
        precondition(permissions == [0o700,0o600])
        let other = directory.appendingPathComponent("library.json")
        let untouched = Data("PRIVATE_HISTORY".utf8)
        try untouched.write(to:other)
        let measurement = try Data(contentsOf:file)
        precondition(!String(decoding:measurement,as:UTF8.self).contains("PRIVATE_HISTORY"))
        paused.clear()
        let cleared = PerformanceStore(directory:directory)
        precondition(!cleared.enabled && cleared.samples.isEmpty)
        cleared.setEnabled(true)
        for n in 0...509 {cleared.record(row(age:Double(n)))}
        cleared.flush()
        let bounded = PerformanceStore(directory:directory)
        precondition(bounded.samples == cleared.samples && bounded.samples.count == 500)
        precondition(bounded.samples[0].date > Date().addingTimeInterval(-505))
        precondition(bounded.samples.first!.date < bounded.samples.last!.date)

        // Inject a previously valid on-disk entry that has aged out.
        var object = try JSONSerialization.jsonObject(with:measurement) as! [String:Any]
        var items = object["samples"] as! [[String:Any]]
        items[0]["date"] = Date().addingTimeInterval(-31*86400).timeIntervalSinceReferenceDate
        object["samples"] = items
        try JSONSerialization.data(withJSONObject:object).write(to:file)
        let trimmed = PerformanceStore(directory:directory)
        trimmed.flush()
        precondition(trimmed.samples.map(\.id) == [b.id])
        let again = PerformanceStore(directory:directory)
        precondition(!again.enabled && again.samples == trimmed.samples)
        again.setEnabled(true)
        again.record(row())
        await Task.yield()
        let generation = again.generation
        again.clear()
        await Task.yield()
        again.flush()
        precondition(generation != again.generation)
        precondition(PerformanceStore(directory:directory).samples.isEmpty)
        let protected = try Data(contentsOf:other)
        precondition(protected == untouched)

        // Do not silently replace a corrupted file on launch or exit.
        let damaged = Data("PRIVATE_BROKEN_METADATA".utf8)
        try damaged.write(to:file)
        let bad = PerformanceStore(directory:directory)
        bad.record(row())
        bad.setEnabled(true)
        bad.flush()
        let bytes = try Data(contentsOf:file)
        precondition(!bad.issue.isEmpty && !bad.enabled && !bad.issue.contains("PRIVATE") && bytes == damaged)
        bad.clear()
        precondition(bad.issue.isEmpty && !bad.enabled)
        bad.setEnabled(true)
        bad.record(a)
        bad.flush()
        precondition(PerformanceStore(directory:directory).samples == [a])
        try damaged.write(to:file)
        bad.record(b)
        bad.flush()
        let replaced = try Data(contentsOf:file)
        precondition(!bad.issue.isEmpty && replaced == damaged)

        // Neither capture nor reset follows links to unrelated files.
        try fm.removeItem(at:file)
        try fm.createSymbolicLink(at:file,withDestinationURL:other)
        let alias = root.appendingPathComponent("Alias", isDirectory:true)
        let aliasParent = root.appendingPathComponent("AliasParent", isDirectory:true)
        try fm.createSymbolicLink(at:alias,withDestinationURL:directory)
        try fm.createSymbolicLink(at:aliasParent,withDestinationURL:directory.deletingLastPathComponent())
        for folder in [directory,alias,aliasParent.appendingPathComponent("Performans")] {
            let redirected = PerformanceStore(directory:folder)
            redirected.setEnabled(true)
            redirected.record(a)
            redirected.clear()
            redirected.flush()
            precondition(!redirected.issue.isEmpty && !redirected.enabled)
        }
        let kind = try fm.attributesOfItem(atPath:file.path)[.type] as? FileAttributeType
        precondition(kind == .typeSymbolicLink)
        try fm.removeItem(at:file)
        try fm.linkItem(at:other,to:file)
        let linked = PerformanceStore(directory:directory)
        linked.clear()
        let final = try Data(contentsOf:file)
        precondition(!linked.issue.isEmpty && final == untouched)
        try await destinations(root)
        print("OK local performance retention, pause, ordered clear, restart, malformed files and link isolation")
    }
}
