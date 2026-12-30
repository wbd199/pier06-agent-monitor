import Foundation

/// Serialises SQLite reads and file watches. The CLI quota command runs separately and cannot stall updates.
public final class Monitor: @unchecked Sendable {
    public typealias Update = (Snapshot) -> Void
    private var reader: Reader
    private let handler: Update
    private let io = DispatchQueue(label: "local.pier06.reader", qos: .utility)
    private let quotaIO = DispatchQueue(label: "local.pier06.usage", qos: .background)
    private var timer: DispatchSourceTimer?
    private var displayActive = true
    private var watches: [String: DispatchSourceFileSystemObject] = [:]
    private var directoryWatcher: DirectoryWatcher?
    private var watchedRoots = [String]()
    private var rescan = false
    private var dirty = Set<String>()
    private var scheduled = false
    private var catchingUp = false
    private var previous: Snapshot?
    private var lastRequest = Date.distantPast
    private var retry: TimeInterval = 300
    private var limits = Limit.antigravityDefault
    private var antigravityStatus: QuotaStatus = .waiting
    private var quotaGeneration = 0
    private var showingAntigravity = false
    private var runningAntigravity = false
    private let quotaEnabled: Bool

    public init(reader: Reader, quotaEnabled: Bool = true, handler: @escaping Update) {
        self.reader = reader
        self.quotaEnabled = quotaEnabled
        self.handler = handler
    }
    public func start(displayActive: Bool = true) {
        io.async { [self] in
            guard self.timer == nil else { return }
            self.displayActive = displayActive
            self.rescan = true
            let tick = DispatchSource.makeTimerSource(queue: self.io)
            tick.setEventHandler { [weak self] in self?.update() }
            self.schedule(tick, initial: true)
            self.timer = tick
            tick.resume()
        }
    }
    private func schedule(_ tick: DispatchSourceTimer, initial: Bool = false) {
        // While the display sleeps, collect persisted changes in one pass. Keeping the
        // cursors lets a wake-up consume just the tail, including a new local day.
        tick.schedule(deadline: initial || displayActive ? .now() : .now() + 30,
                      repeating: displayActive ? .milliseconds(500) : .seconds(30),
                      leeway: displayActive ? .milliseconds(35) : .seconds(3))
    }

    public func setDisplayActive(_ active: Bool) {
        io.async { [self] in
            guard let timer, active != displayActive else { return }
            displayActive = active
            rescan = true
            if !active { removeWatches() }
            schedule(timer)
        }
    }

    private func removeWatches() {
        directoryWatcher?.stop()
        directoryWatcher = nil
        watchedRoots = []
        desired = []
        checkNext = 0
        dirty.removeAll()
        for source in watches.values { source.cancel() }
        watches = [:]
    }

    public func stop() {
        io.async { [self] in
            timer?.cancel()
            timer = nil
            removeWatches()
            previous = nil
        }
    }
    /// Change all inputs on the monitor's serial queue. A new reader also rebuilds the day's filtered ledger.
    public func configure(_ plan: ConnectionPlan) {
        io.async { [self] in
            guard reader.plan != plan else { return }
            reader = Reader(home: reader.home, keepRecent: reader.keepRecent, telemetry: reader.telemetry, plan: plan)
            dirty.removeAll()
            previous = nil
            checkNext = 0
            if !plan.enabled.contains(.antigravity) {
                quotaGeneration += 1
                lastRequest = .distantPast
                limits = Limit.antigravityDefault
                antigravityStatus = .waiting
            }
            update(rediscover: true)
        }
    }

    public func wake() { io.async { self.update(rediscover: true) } }

    public func demand(antigravityVisible: Bool, antigravityRunning: Bool) {
        io.async {
            let was = self.showingAntigravity || self.runningAntigravity
            self.showingAntigravity = antigravityVisible
            self.runningAntigravity = antigravityRunning
            if self.displayActive && !was && (antigravityVisible || antigravityRunning) { self.update() }
        }
    }

    private func requestQuota(_ now: Date) {
        guard displayActive, reader.plan.enabled.contains(.antigravity), quotaEnabled, antigravityStatus != .reading,
            now.timeIntervalSince(lastRequest) >= retry
        else { return }
        lastRequest = now
        antigravityStatus = .reading
        let generation = quotaGeneration
        quotaIO.async { [weak self] in
            let (new, status) = AntigravityQuotaReader.read()
            self?.quotaCompleted(new, status, generation)
        }
    }
    private func quotaCompleted(_ new: [Limit], _ status: QuotaStatus, _ generation: Int) {
        io.async {
            guard self.reader.plan.enabled.contains(.antigravity), self.quotaGeneration == generation else { return }
            self.usageResult(new, status)
            self.update()
        }
    }
    private func usageResult(_ new: [Limit], _ status: QuotaStatus) {
        antigravityStatus = status
        limits = AntigravitySummary.keep(limits, status == .available ? new : [], at: Date())
        retry = status == .failed ? 900 : 300
    }

    private func update(rediscover: Bool = false, backgroundPass: Int = 0) {
        guard timer != nil else { return }
        let now = Date()
        var snapshot = autoreleasepool { reader.snapshot(at: now, changed: dirty, rediscover: rediscover || rescan) }
        rescan = false
        dirty.removeAll(keepingCapacity: true)
        if showingAntigravity || runningAntigravity || snapshot.active.contains(where: { $0.source.platform == .antigravity }) {
            requestQuota(now)
        }
        snapshot.metrics.antigravityLimits = reader.plan.enabled.contains(.antigravity) ? limits.map { $0.valid(at: now) } : []
        snapshot.metrics.antigravityStatus = antigravityStatus
        if previous != snapshot {
            previous = snapshot
            let value = snapshot
            DispatchQueue.main.async { [weak self] in self?.handler(value) }
        }
        if displayActive { updateWatches() }
        // 分块读取大文件时尽快消化已发现的积压，避免半条记录占用内存直到下一次轮询。
        // 熄屏每轮最多续读 16 次，持续写入也能回到低频检查。
        guard reader.hasPending, !catchingUp, displayActive || backgroundPass < 16 else { return }
        catchingUp = true
        let next = displayActive ? 0 : backgroundPass + 1
        io.asyncAfter(deadline: .now() + (displayActive ? 0.015 : 0.25)) { [weak self] in
            guard let self else { return }
            self.catchingUp = false
            if self.reader.hasPending { self.update(backgroundPass: next) }
        }
    }

    private var checkNext: TimeInterval = 0
    private var desired = Set<String>()
    private func scheduleRefresh() {
        guard displayActive, !scheduled else { return }
        scheduled = true
        io.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.scheduled = false
            if self.displayActive && (!self.dirty.isEmpty || self.rescan) { self.update() }
        }
    }

    // FSEvents 能看到首次出现的文件。原有文件监听继续处理索引和热文件的写入。
    private func watchFolders() {
        let roots = reader.roots
        guard roots != watchedRoots else { return }
        directoryWatcher?.stop()
        directoryWatcher = DirectoryWatcher(paths: roots, queue: io) { [weak self] events in
            guard let self, self.displayActive else { return }
            for event in events {
                if event.needsRescan { self.rescan = true }
                let path = event.path
                guard path.hasSuffix(".db") || path.hasSuffix(".db-wal")
                    || path.hasSuffix(".sqlite") || path.hasSuffix(".sqlite-wal")
                    || path.hasSuffix(".json") || path.hasSuffix(".jsonl.zstd")
                    || TranscriptNames.codexSession.matches(path) else { continue }
                if !self.desired.contains(path) { self.rescan = true }
                self.dirty.insert(path)
            }
            if !self.dirty.isEmpty || self.rescan { self.scheduleRefresh() }
        }
        // 再扫一次，覆盖目录在上次扫描与开始监听之间创建或写入的窗口。
        if directoryWatcher != nil || roots.isEmpty {
            watchedRoots = roots
            rescan = true
            scheduleRefresh()
        } else {
            watchedRoots = []
        }
    }

    private func updateWatches() {
        let paths = reader.watched
        let now = ProcessInfo.processInfo.systemUptime
        guard paths != desired || now >= checkNext else { return }
        desired = paths
        watchFolders()
        checkNext = now + 2
        for path in watches.keys.filter({ !paths.contains($0) }) { watches.removeValue(forKey: path)?.cancel() }
        for path in paths where watches[path] == nil && watches.count < 128 {
            let fd = open(path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .extend, .delete, .rename, .revoke], queue: io)
            source.setCancelHandler { close(fd) }
            source.setEventHandler { [weak self] in
                guard let self, let current = self.watches[path], current.handle == UInt(fd) else { return }
                if !current.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                    self.watches.removeValue(forKey: path)?.cancel()
                    self.checkNext = 0
                }
                self.dirty.insert(path)
                self.scheduleRefresh()
            }
            watches[path] = source
            source.resume()
        }
    }
}
