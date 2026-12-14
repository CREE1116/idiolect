@preconcurrency import AVFoundation
import Foundation
import os

private let mlxLogger = Logger(subsystem: "com.leejongmin.idiolect", category: "mlx_asr")

struct IdiolectMLXConfig: Codable, Sendable, Equatable {
    var vocabBiasingEnabled: Bool
    var idleSleepSeconds: Int
    var port: Int
    var hfRepoId: String

    static let defaultConfig = IdiolectMLXConfig(
        vocabBiasingEnabled: true,
        idleSleepSeconds: 300,
        port: 18432,
        hfRepoId: "lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"
    )
}

struct IdiolectMLXRuntimeStatus: Sendable, Equatable {
    let runtimeInstalled: Bool
    let pythonFound: Bool
    let pythonPackagesOk: Bool
    let scriptFound: Bool
    let modelInstalled: Bool
    let daemonRunning: Bool
    let modelLoaded: Bool
    let modelName: String
    let modelSizeLabel: String
    let lastLatencyMs: Double
    let personalSampleCount: Int
    let personalPendingCount: Int
    let personalLoraActive: Bool
    let isTrainingPersonal: Bool
    let personalTrainStep: Int
    let personalTrainTotalSteps: Int
    let personalTrainLoss: Double
    let lastPersonalTrainAt: String
    let acousticRagCount: Int
    let diagnosticDetail: String?
}

struct AcousticRAGNeighbor: Codable, Sendable, Equatable, Hashable {
    let term: String
    let similarity: Double
}

struct AcousticRAGNode: Codable, Sendable, Identifiable, Equatable {
    let id: Int
    let term: String
    let language: String
    let app_bundle: String
    let count: Int
    let is_correction: Bool
    let x: Double
    let y: Double
    let neighbors: [AcousticRAGNeighbor]
}

struct AcousticRAGEdge: Codable, Sendable, Equatable {
    let from: Int
    let to: Int
    let similarity: Double
}

struct AcousticRAGMapResponse: Codable, Sendable, Equatable {
    let nodes: [AcousticRAGNode]
    let edges: [AcousticRAGEdge]
    let total_vectors: Int
}

/// Dedicated persistent MLX runtime engine for Idiolect-ASR-0.6B (Advanced Mode).
/// Keeps the fused 8-bit MLX model warm in Unified Memory for ~200-350ms 1-pass
/// transcription + filler removal + punctuation + Ko-En vocab biasing.
final class IdiolectMLXSpeechEngine: SpeechEngine, @unchecked Sendable {
    let displayName = "Idiolect-ASR 0.6B Global v0.6 (MLX)"
    let engineId = "idiolect-mlx"
    let capabilities = SpeechEngineCapabilities(
        supportsStreaming: false,
        supportsWordTimestamps: true,
        supportsContextualBias: true,
        memoryFootprintLabel: "~960 MB (8-bit MLX)"
    )

    private let lock = NSLock()
    private var config: IdiolectMLXConfig
    private var process: Process?
    private var installProcess: Process?
    private var preparedVocab: [String] = []
    private var preparedLocale: String = "ko-KR"
    private var preparedAppBundle: String = ""
    private var preparedStyle: String = ""
    private var preparedContext: String = ""
    private var streamCallback: (@Sendable (SpeechTranscriptUpdate) -> Void)?
    private var lastLatencyMs: Double = 0
    private var cachedPythonVerify: (path: String, ok: Bool, error: String?, checkedAt: Date)? = nil
    private var inFlightWarmup: Task<Void, Error>? = nil

    init(config: IdiolectMLXConfig = .defaultConfig) {
        self.config = config
    }

    deinit {
        shutdown()
    }

    func updateConfig(_ newConfig: IdiolectMLXConfig) {
        lock.withLock {
            self.config = newConfig
        }
    }

    // MARK: - Path Discovery (Zero manual path input!)

    static var modelsBaseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Idiolect/Models", isDirectory: true)
    }

    static var runtimeBaseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Idiolect/runtime", isDirectory: true)
    }

    static var targetModelDirectory: URL {
        modelsBaseDirectory.appendingPathComponent("idiolect-asr-0.6b-global-v0.6-8bit", isDirectory: true)
    }

    static var personalLoraDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Idiolect/personal_lora", isDirectory: true)
    }

    static func pythonCandidates() -> [URL] {
        [runtimeBaseDirectory.appendingPathComponent(".venv/bin/python")]
    }

    static func resolvePythonExecutable() -> URL? {
        let fm = FileManager.default
        return pythonCandidates().first { fm.isExecutableFile(atPath: $0.path) }
    }

    static func resolveDaemonScript() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("idiolect_asr_daemon.py"))
        }
        if Bundle.main.bundleURL.pathExtension != "app" {
            candidates.append(
                URL(fileURLWithPath: fm.currentDirectoryPath)
                    .appendingPathComponent("scripts/idiolect_asr_daemon.py")
            )
        }
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    static let huggingFaceRepoID = "lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"
    private static let minimumModelWeightsBytes: Int64 = 50 * 1024 * 1024

    static func isValidModelDirectory(_ dir: URL) -> Bool {
        let fm = FileManager.default
        let weights = dir.appendingPathComponent("model.safetensors")
        let config = dir.appendingPathComponent("config.json")
        guard fm.fileExists(atPath: weights.path), fm.fileExists(atPath: config.path) else {
            return false
        }
        guard let attrs = try? fm.attributesOfItem(atPath: weights.path),
              let bytes = attrs[.size] as? Int64,
              bytes >= minimumModelWeightsBytes else {
            return false
        }
        let tokenizerFiles = ["tokenizer.json", "tokenizer_config.json", "vocab.json"]
        return tokenizerFiles.contains { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
    }

    static func resolveModelDirectory() -> URL? {
        let candidates: [URL] = [
            modelsBaseDirectory.appendingPathComponent("idiolect-asr-0.6b-global-v0.6-8bit"),
            modelsBaseDirectory.appendingPathComponent("idiolect-asr-0.6b-global-v0.5-8bit"),
            modelsBaseDirectory.appendingPathComponent("idiolect-asr-0.6b-koen-v0.3-8bit"),
            modelsBaseDirectory.appendingPathComponent("idiolect-asr-0.6b-koen-8bit"),
        ]
        return candidates.first { isValidModelDirectory($0) }
    }

    static func modelSizeLabel(for dir: URL?) -> String {
        guard let dir, isValidModelDirectory(dir) else { return "미설치" }
        let weights = dir.appendingPathComponent("model.safetensors")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: weights.path),
           let bytes = attrs[.size] as? Int64 {
            let mb = Double(bytes) / (1024.0 * 1024.0)
            return String(format: "%.0f MB", mb)
        }
        return "설치됨"
    }

    private func verifyPythonPackages(_ py: URL, force: Bool = false) async -> (ok: Bool, error: String?) {
        if !force, let cached = lock.withLock({ self.cachedPythonVerify }),
           cached.path == py.path,
           Date().timeIntervalSince(cached.checkedAt) < 30 {
            return (cached.ok, cached.error)
        }

        let result: (ok: Bool, error: String?) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = py
                proc.arguments = ["-c", "import mlx.core, mlx_audio, mlx_lm, soundfile, huggingface_hub"]
                proc.environment = Self.sanitizedProcessEnvironment()
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                do {
                    try proc.run()
                    let deadline = Date().addingTimeInterval(6.0)
                    while proc.isRunning && Date() < deadline {
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    if proc.isRunning {
                        proc.terminate()
                        continuation.resume(returning: (false, "Python 패키지 점검 시간 초과"))
                        return
                    }
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    if proc.terminationStatus == 0 {
                        continuation.resume(returning: (true, nil))
                    } else {
                        let txt = String(data: data, encoding: .utf8) ?? ""
                        let lastLine = txt.split(separator: "\n").last.map(String.init) ?? "패키지 로드 실패"
                        continuation.resume(returning: (false, lastLine))
                    }
                } catch {
                    continuation.resume(returning: (false, error.localizedDescription))
                }
            }
        }

        lock.withLock {
            self.cachedPythonVerify = (path: py.path, ok: result.ok, error: result.error, checkedAt: Date())
        }
        return result
    }

    func fetchStatus(verifyPython: Bool = false) async -> IdiolectMLXRuntimeStatus {
        let py = Self.resolvePythonExecutable()
        let script = Self.resolveDaemonScript()
        let modelDir = Self.resolveModelDirectory()
        let cfg = lock.withLock { config }
        let cachedLatency = lock.withLock { lastLatencyMs }

        var daemonUp = false
        var daemonModelExists: Bool?
        var modelLoaded = false
        var reportedLatency = cachedLatency
        var personalSampleCount = 0
        var personalPendingCount = 0
        var personalLoraActive = false
        var isTrainingPersonal = false
        var personalTrainStep = 0
        var personalTrainTotalSteps = 0
        var personalTrainLoss = 0.0
        var lastPersonalTrainAt = ""
        var acousticRagCount = 0

        let ragMetaURL = Self.personalLoraDirectory.appendingPathComponent("acoustic_rag/meta.json")
        if let ragData = try? Data(contentsOf: ragMetaURL),
           let arr = try? JSONSerialization.jsonObject(with: ragData) as? [[String: Any]] {
            var uniq = Set<String>()
            for item in arr {
                let t = (item["term"] as? String ?? "").lowercased()
                let l = item["language"] as? String ?? ""
                if !t.isEmpty { uniq.insert("\(t)|\(l)") }
            }
            acousticRagCount = uniq.count
        }

        // Fallback local disk inspection even before daemon starts
        let personalDir = Self.personalLoraDirectory
        let samplesDir = personalDir.appendingPathComponent("samples", isDirectory: true)
        var sampleStems: [String] = []
        if let files = try? FileManager.default.contentsOfDirectory(atPath: samplesDir.path) {
            sampleStems = files
                .filter { $0.hasSuffix(".json") }
                .map { String($0.dropLast(5)) }
                .sorted()
            personalSampleCount = sampleStems.count
        }
        personalLoraActive = FileManager.default.fileExists(
            atPath: personalDir.appendingPathComponent("personal_audio_ln.safetensors").path
        )
        if let stateData = try? Data(contentsOf: personalDir.appendingPathComponent("personal_state.json")),
           let stObj = try? JSONSerialization.jsonObject(with: stateData) as? [String: Any] {
            if let lastId = stObj["last_trained_sample_id"] as? String, !lastId.isEmpty {
                personalPendingCount = sampleStems.filter { $0 > lastId }.count
            } else {
                let trainedCnt = (stObj["trained_sample_count"] as? Int) ?? 0
                personalPendingCount = max(0, personalSampleCount - trainedCnt)
            }
            lastPersonalTrainAt = (stObj["last_trained_at"] as? String) ?? ""
        } else {
            personalPendingCount = personalSampleCount
        }

        var pythonPackagesOk = false
        var diagnosticDetail: String? = nil
        if let py {
            let shouldCheck = verifyPython || lock.withLock({ self.cachedPythonVerify?.path != py.path })
            if shouldCheck {
                let res = await verifyPythonPackages(py, force: verifyPython)
                pythonPackagesOk = res.ok
                if !res.ok {
                    diagnosticDetail = res.error
                }
            } else if let cached = lock.withLock({ self.cachedPythonVerify }) {
                pythonPackagesOk = cached.ok
                if !cached.ok {
                    diagnosticDetail = cached.error
                }
            }
        }

        var daemonModelDir: String? = nil
        if let url = URL(string: "http://127.0.0.1:\(cfg.port)/health") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 0.6
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                daemonUp = (obj["ready"] as? Bool) ?? true
                daemonModelExists = obj["model_exists"] as? Bool
                daemonModelDir = obj["model_dir"] as? String
                modelLoaded = (obj["model_loaded"] as? Bool) ?? false
                if let lat = obj["last_latency_ms"] as? Double, lat > 0 {
                    reportedLatency = lat
                }
                if let cnt = obj["personal_sample_count"] as? Int { personalSampleCount = cnt }
                if let pend = obj["personal_pending_count"] as? Int { personalPendingCount = pend }
                if let act = obj["personal_lora_active"] as? Bool { personalLoraActive = act }
                if let tr = obj["is_training_personal"] as? Bool { isTrainingPersonal = tr }
                if let st = obj["personal_train_step"] as? Int { personalTrainStep = st }
                if let tot = obj["personal_train_total_steps"] as? Int { personalTrainTotalSteps = tot }
                if let ls = obj["personal_train_loss"] as? Double { personalTrainLoss = ls }
                if let at = obj["last_personal_train_at"] as? String { lastPersonalTrainAt = at }
                if let rc = obj["acoustic_rag_count"] as? Int { acousticRagCount = rc }
            }
        }

        let modelValid = (modelDir != nil)
        let runtimeReady = (py != nil && pythonPackagesOk && script != nil)
        let daemonPointsElsewhere: Bool = {
            guard daemonUp, let dDir = daemonModelDir, !dDir.isEmpty else { return false }
            guard let expected = modelDir?.path else { return true }
            return URL(fileURLWithPath: dDir).standardizedFileURL.path != URL(fileURLWithPath: expected).standardizedFileURL.path
        }()

        if daemonUp && diagnosticDetail == nil {
            if !runtimeReady || !modelValid {
                diagnosticDetail = "이전 MLX 데몬이 백그라운드에 남아 있지만 앱 관리 런타임/모델이 없습니다. '점검 및 복구' 또는 '전용 모델 설치'를 눌러주세요."
            } else if daemonModelExists == false || daemonPointsElsewhere {
                let name = daemonModelDir.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "알 수 없음"
                diagnosticDetail = "실행 중인 데몬이 다른/삭제된 모델 경로(\(name))를 참조 중입니다. '점검 및 복구'로 재연결하세요."
            }
        }

        let effectiveModelLoaded = modelLoaded && (daemonModelExists ?? true) && runtimeReady && modelValid && !daemonPointsElsewhere
        return IdiolectMLXRuntimeStatus(
            runtimeInstalled: runtimeReady,
            pythonFound: py != nil,
            pythonPackagesOk: pythonPackagesOk,
            scriptFound: script != nil,
            modelInstalled: modelValid,
            daemonRunning: daemonUp,
            modelLoaded: effectiveModelLoaded,
            modelName: modelValid ? (modelDir?.lastPathComponent ?? "idiolect-asr-0.6b-global-v0.6-8bit") : "idiolect-asr-0.6b-global-v0.6-8bit",
            modelSizeLabel: modelValid ? Self.modelSizeLabel(for: modelDir) : "미설치",
            lastLatencyMs: reportedLatency,
            personalSampleCount: personalSampleCount,
            personalPendingCount: personalPendingCount,
            personalLoraActive: personalLoraActive,
            isTrainingPersonal: isTrainingPersonal,
            personalTrainStep: personalTrainStep,
            personalTrainTotalSteps: personalTrainTotalSteps,
            personalTrainLoss: personalTrainLoss,
            lastPersonalTrainAt: lastPersonalTrainAt,
            acousticRagCount: acousticRagCount,
            diagnosticDetail: diagnosticDetail
        )
    }

    func fetchAcousticRAGMap() async -> AcousticRAGMapResponse? {
        let cfg = lock.withLock { config }
        if let url = URL(string: "http://127.0.0.1:\(cfg.port)/rag_map") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 3.0
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let decoded = try? JSONDecoder().decode(AcousticRAGMapResponse.self, from: data) {
                return decoded
            }
        }
        return nil
    }

    func clearAcousticRAG() async {
        let cfg = lock.withLock { config }
        var clearedViaDaemon = false
        if let url = URL(string: "http://127.0.0.1:\(cfg.port)/rag_clear") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 3.0
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                clearedViaDaemon = true
            }
        }
        if !clearedViaDaemon {
            let personalDir = Self.personalLoraDirectory
            let fm = FileManager.default
            let targets = [
                personalDir.appendingPathComponent("acoustic_rag/meta.json"),
                personalDir.appendingPathComponent("acoustic_rag/vectors.npy"),
                personalDir.appendingPathComponent("qwen_tt_personal.npz"),
            ]
            for fileURL in targets {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    /// Stops any running MLX daemon and cleanly removes the isolated Python runtime and downloaded models.
    /// Optionally also removes `personal_lora` (voice adaptation & acoustic RAG data) when `includePersonalData` is true.
    /// Returns total freed bytes on disk.
    func wipeRuntimeAndModels(includePersonalData: Bool = false) async -> Int64 {
        await stopDaemon()
        let fm = FileManager.default
        var targets: [URL] = [Self.runtimeBaseDirectory, Self.modelsBaseDirectory]
        if includePersonalData {
            targets.append(Self.personalLoraDirectory)
        }
        var freedBytes: Int64 = 0
        for dir in targets {
            guard fm.fileExists(atPath: dir.path) else { continue }
            freedBytes += Self.directoryByteSize(dir)
            try? fm.removeItem(at: dir)
        }
        return freedBytes
    }

    private static func directoryByteSize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey],
            options: []
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
                  vals.isRegularFile == true else { continue }
            total += Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
        }
        return total
    }

    // MARK: - Daemon Lifecycle

    /// Child-process environment with stale TLS/proxy settings removed. A leftover `SSL_CERT_FILE` (etc.) pointing at a
    /// deleted temp certificate makes Python's `ssl.create_default_context` raise FileNotFoundError, so downloads fail.
    static func sanitizedProcessEnvironment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        let fm = FileManager.default
        let caFileKeys = [
            "SSL_CERT_FILE", "REQUESTS_CA_BUNDLE", "CURL_CA_BUNDLE", "PIP_CERT",
            "GIT_SSL_CAINFO", "AWS_CA_BUNDLE", "NODE_EXTRA_CA_CERTS",
            "GRPC_DEFAULT_SSL_ROOTS_FILE_PATH", "npm_config_cafile",
        ]
        var droppedStale = false
        for key in caFileKeys {
            if let path = env[key], !path.isEmpty, !fm.fileExists(atPath: path) {
                env.removeValue(forKey: key)
                droppedStale = true
            }
        }
        if let dir = env["SSL_CERT_DIR"], !dir.isEmpty, !fm.fileExists(atPath: dir) {
            env.removeValue(forKey: "SSL_CERT_DIR")
        }
        if droppedStale {
            for key in ["HTTPS_PROXY", "HTTP_PROXY", "https_proxy", "http_proxy", "ALL_PROXY", "all_proxy"] {
                if let v = env[key], v.contains("127.0.0.1") || v.contains("localhost") {
                    env.removeValue(forKey: key)
                }
            }
        }
        return env
    }

    static func modelMissingError() -> NSError {
        NSError(
            domain: "Idiolect.MLX",
            code: -2,
            userInfo: [NSLocalizedDescriptionKey: "Idiolect-ASR 모델이 설치되지 않았습니다."]
        )
    }

    static var hasManagedModel: Bool {
        isValidModelDirectory(targetModelDirectory)
    }

    static var daemonLogURL: URL {
        runtimeBaseDirectory.appendingPathComponent("daemon.log")
    }

    private static func readDaemonLogTail() -> String {
        guard let data = try? Data(contentsOf: daemonLogURL),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
            .split(separator: "\n")
            .suffix(4)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Gracefully stops any MLX daemon listening on the configured port (including orphaned daemons
    /// from a previous app launch) as well as our own child Process handle.
    func stopDaemon() async {
        let cfg = lock.withLock { config }
        if let url = URL(string: "http://127.0.0.1:\(cfg.port)/shutdown") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 1.5
            _ = try? await URLSession.shared.data(for: req)
        }
        shutdown()
        if let healthURL = URL(string: "http://127.0.0.1:\(cfg.port)/health") {
            for _ in 0..<10 {
                var req = URLRequest(url: healthURL)
                req.timeoutInterval = 0.25
                if (try? await URLSession.shared.data(for: req)) == nil {
                    break
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func ensureDaemonAndWarmup(forceRestart: Bool = false) async throws {
        if !forceRestart, let existing = lock.withLock({ self.inFlightWarmup }) {
            try await existing.value
            return
        }
        let task = Task<Void, Error> {
            try await self.performDaemonAndWarmup(forceRestart: forceRestart)
        }
        lock.withLock { self.inFlightWarmup = task }
        defer {
            lock.withLock {
                if self.inFlightWarmup == task {
                    self.inFlightWarmup = nil
                }
            }
        }
        try await task.value
    }

    private func performDaemonAndWarmup(forceRestart: Bool = false) async throws {
        let cfg = lock.withLock { config }
        guard let modelDir = Self.resolveModelDirectory() else {
            throw Self.modelMissingError()
        }
        let healthURL = URL(string: "http://127.0.0.1:\(cfg.port)/health")!

        if forceRestart {
            await stopDaemon()
        }

        // Already alive?
        var alreadyAlive = false
        var daemonModelDir: String? = nil
        var daemonModelExists = true
        if !forceRestart {
            do {
                var req = URLRequest(url: healthURL)
                req.timeoutInterval = 0.5
                let (data, resp) = try await URLSession.shared.data(for: req)
                alreadyAlive = (resp as? HTTPURLResponse)?.statusCode == 200
                if alreadyAlive,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    daemonModelDir = obj["model_dir"] as? String
                    daemonModelExists = (obj["model_exists"] as? Bool) ?? true
                }
            } catch {
                alreadyAlive = false
            }
        }

        if !alreadyAlive {
            guard let py = Self.resolvePythonExecutable(),
                  let script = Self.resolveDaemonScript() else {
                throw NSError(
                    domain: "Idiolect.MLX",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "MLX 전용 런타임 환경을 찾을 수 없습니다."]
                )
            }

            try? FileManager.default.createDirectory(at: Self.runtimeBaseDirectory, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: Self.daemonLogURL.path, contents: nil)
            let logHandle = try? FileHandle(forWritingTo: Self.daemonLogURL)

            let proc = Process()
            proc.executableURL = py
            proc.arguments = [
                script.path,
                "--port", String(cfg.port),
                "--model-dir", modelDir.path,
                "--idle-sleep", String(cfg.idleSleepSeconds)
            ]
            proc.standardOutput = logHandle ?? FileHandle.nullDevice
            proc.standardError = logHandle ?? FileHandle.nullDevice
            proc.environment = Self.sanitizedProcessEnvironment()
            try proc.run()

            lock.withLock {
                self.process = proc
            }
            mlxLogger.info("Launched Idiolect MLX daemon pid=\(proc.processIdentifier) on port \(cfg.port)")

            // Wait up to 30s for cold Python/MLX imports to bind HTTP, failing fast if the process exits
            var ready = false
            for _ in 0..<150 {
                try await Task.sleep(for: .milliseconds(200))
                if !proc.isRunning {
                    try? logHandle?.close()
                    let tail = Self.readDaemonLogTail()
                    let detail = tail.isEmpty ? "MLX 데몬이 예기치 않게 종료되었습니다 (exit \(proc.terminationStatus))." : "MLX 데몬 시작 실패: \(tail)"
                    throw NSError(
                        domain: "Idiolect.MLX",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: detail]
                    )
                }
                var req = URLRequest(url: healthURL)
                req.timeoutInterval = 0.4
                if let (_, resp) = try? await URLSession.shared.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200 {
                    ready = true
                    break
                }
            }
            guard ready else {
                let tail = Self.readDaemonLogTail()
                let detail = tail.isEmpty ? "MLX 런타임 데몬 시작 시간이 초과되었습니다." : "MLX 데몬 응답 없음: \(tail)"
                throw NSError(
                    domain: "Idiolect.MLX",
                    code: -3,
                    userInfo: [NSLocalizedDescriptionKey: detail]
                )
            }
        }

        // Trigger warm load with explicit resolved model_dir and verify HTTP 200
        var warmReq = URLRequest(url: URL(string: "http://127.0.0.1:\(cfg.port)/warmup")!)
        warmReq.httpMethod = "POST"
        warmReq.timeoutInterval = 25
        warmReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        warmReq.httpBody = try? JSONSerialization.data(withJSONObject: ["model_dir": modelDir.path])

        let (warmData, warmResp) = try await URLSession.shared.data(for: warmReq)
        let statusCode = (warmResp as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode != 200 {
            // If an existing/stale daemon failed to load (e.g. old venv or dead path), restart once cleanly.
            if alreadyAlive && !forceRestart {
                mlxLogger.warning("Existing MLX daemon warmup failed (HTTP \(statusCode), staleDir=\(daemonModelDir ?? "nil"), exists=\(daemonModelExists)) — restarting daemon")
                try await ensureDaemonAndWarmup(forceRestart: true)
                return
            }
            var errMsg = String(data: warmData, encoding: .utf8) ?? "HTTP \(statusCode)"
            if let obj = try? JSONSerialization.jsonObject(with: warmData) as? [String: Any],
               let parsed = obj["error"] as? String, !parsed.isEmpty {
                errMsg = parsed
            }
            if errMsg.localizedCaseInsensitiveContains("not found") || errMsg.localizedCaseInsensitiveContains("missing") {
                throw Self.modelMissingError()
            }
            throw NSError(
                domain: "Idiolect.MLX",
                code: -4,
                userInfo: [NSLocalizedDescriptionKey: "Idiolect-ASR 모델 적재 실패: \(errMsg)"]
            )
        }
    }

    func sleepModel() async {
        let cfg = lock.withLock { config }
        guard let url = URL(string: "http://127.0.0.1:\(cfg.port)/sleep") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 2
        _ = try? await URLSession.shared.data(for: req)
    }

    static func mlxLanguageName(forLocale locale: String) -> String {
        let lower = locale.lowercased()
        if lower.hasPrefix("en") { return "English" }
        if lower.hasPrefix("ja") { return "Japanese" }
        if lower.hasPrefix("zh") { return "Chinese" }
        return "Korean"
    }

    func setPreparedAppBundle(_ bundleId: String?) {
        lock.withLock {
            self.preparedAppBundle = bundleId ?? ""
        }
    }

    func setPreparedStyle(_ style: String) {
        lock.withLock {
            self.preparedStyle = style
        }
    }

    func setPreparedContext(_ context: String) {
        lock.withLock {
            self.preparedContext = context
        }
    }

    /// Silently sends temporary PCM + user-corrected text to the MLX daemon to extract on-device
    /// audio_tower feature tensors for background Personal LoRA evolution. Raw PCM is never persisted.
    func captureCorrection(
        pcm16k: [Float],
        correctedText: String,
        vocab: [String],
        language: String = "Korean",
        appBundle: String = "",
        sampleKind: String = "correction",
        misheardTerm: String = ""
    ) async {
        guard pcm16k.count >= 1600,
              !correctedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Self.resolvePythonExecutable() != nil,
              Self.resolveModelDirectory() != nil else { return }

        let cfg = lock.withLock { config }
        do {
            try await ensureDaemonAndWarmup()
            let url = URL(string: "http://127.0.0.1:\(cfg.port)/capture_correction")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 12
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.setValue(language, forHTTPHeaderField: "X-Language")
            req.setValue("clean", forHTTPHeaderField: "X-Mode")
            req.setValue(sampleKind, forHTTPHeaderField: "X-Sample-Kind")
            if !appBundle.isEmpty, let encApp = appBundle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                req.setValue(encApp, forHTTPHeaderField: "X-App-Bundle")
            }
            if let encText = correctedText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                req.setValue(encText, forHTTPHeaderField: "X-Corrected-Text")
            }
            let trimmedMisheard = misheardTerm.trimmingCharacters(in: .whitespacesAndNewlines)
            if sampleKind == "correction", !trimmedMisheard.isEmpty,
               let encMisheard = trimmedMisheard.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                req.setValue(encMisheard, forHTTPHeaderField: "X-Misheard-Term")
            }
            if cfg.vocabBiasingEnabled, !vocab.isEmpty,
               let encVocab = vocab.prefix(14).joined(separator: ", ").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                req.setValue(encVocab, forHTTPHeaderField: "X-Vocab")
            }
            req.httpBody = pcm16k.withUnsafeBufferPointer { Data(buffer: $0) }
            let (data, _) = try await URLSession.shared.data(for: req)
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let total = (obj["total_samples"] as? Int) ?? 0
                let ragTotal = (obj["rag_total_entries"] as? Int) ?? 0
                let autoTrain = (obj["auto_train_triggered"] as? Bool) ?? false
                mlxLogger.info("Captured \(sampleKind) (lang=\(language), rag=\(ragTotal), loraSamples=\(total), autoTrain=\(autoTrain))")
            }
        } catch {
            mlxLogger.warning("captureCorrection skipped: \(error.localizedDescription)")
        }
    }

    func triggerPersonalTraining() async throws {
        let cfg = lock.withLock { config }
        try await ensureDaemonAndWarmup()
        let url = URL(string: "http://127.0.0.1:\(cfg.port)/train_personal")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw NSError(domain: "Idiolect.MLX", code: -5, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let started = obj["started"] as? Bool, !started {
            let alreadyTraining = (obj["already_training"] as? Bool) ?? false
            if !alreadyTraining {
                let msg = (obj["message"] as? String) ?? "학습을 시작할 수 없습니다."
                throw NSError(domain: "Idiolect.MLX", code: -6, userInfo: [NSLocalizedDescriptionKey: msg])
            }
        }
    }

    func shutdown() {
        let proc = lock.withLock { () -> Process? in
            let p = self.process
            self.process = nil
            return p
        }
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    // MARK: - SpeechEngine Conformance

    func prepare(contextualTerms: [String], localeIdentifier: String) async throws {
        lock.withLock {
            self.preparedVocab = contextualTerms
            self.preparedLocale = localeIdentifier
        }
        // Fire-and-forget ensure daemon is warm if not already running
        try await ensureDaemonAndWarmup()
    }

    func setPreparedVocab(_ terms: [String]) {
        lock.withLock {
            self.preparedVocab = terms
        }
    }

    func startStreaming(onUpdate: @escaping @Sendable (SpeechTranscriptUpdate) -> Void) async throws {
        lock.withLock {
            self.streamCallback = onUpdate
        }
        onUpdate(SpeechTranscriptUpdate(committedText: "", volatileText: "Idiolect-ASR 0.6B 듣는 중..."))
    }

    func appendAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        // PCM is accumulated by AudioCaptureService and passed in full on finishRecognition(compactedPCM16k:)
    }

    func finishRecognition(compactedPCM16k: [Float]) async throws -> String {
        guard compactedPCM16k.count >= 1600 else { return "" }

        let (cfg, vocab, locale, appBundle, style, context) = lock.withLock {
            (self.config, self.preparedVocab, self.preparedLocale, self.preparedAppBundle, self.preparedStyle, self.preparedContext)
        }
        try await ensureDaemonAndWarmup()

        let url = URL(string: "http://127.0.0.1:\(cfg.port)/transcribe")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")

        let langName = Self.mlxLanguageName(forLocale: locale)
        let modeName = "clean"
        req.setValue(langName, forHTTPHeaderField: "X-Language")
        req.setValue(modeName, forHTTPHeaderField: "X-Mode")
        if !appBundle.isEmpty, let encApp = appBundle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            req.setValue(encApp, forHTTPHeaderField: "X-App-Bundle")
        }
        if !style.isEmpty {
            req.setValue(style, forHTTPHeaderField: "X-Style")
        }
        if !context.isEmpty, let encCtx = String(context.prefix(80)).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            req.setValue(encCtx, forHTTPHeaderField: "X-Context")
        }

        if cfg.vocabBiasingEnabled, !vocab.isEmpty {
            let joined = vocab.prefix(12).joined(separator: ", ")
            if let encoded = joined.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                req.setValue(encoded, forHTTPHeaderField: "X-Vocab")
            }
        }

        let pcmData = compactedPCM16k.withUnsafeBufferPointer { ptr in
            Data(buffer: ptr)
        }
        req.httpBody = pcmData

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            // Model deleted while daemon is alive → report as "model missing" instead of a generic inference failure.
            var healthReq = URLRequest(url: URL(string: "http://127.0.0.1:\(cfg.port)/health")!)
            healthReq.timeoutInterval = 1
            if let (hData, _) = try? await URLSession.shared.data(for: healthReq),
               let obj = try? JSONSerialization.jsonObject(with: hData) as? [String: Any],
               (obj["model_exists"] as? Bool) == false {
                throw Self.modelMissingError()
            }
            let bodyStr = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw NSError(
                domain: "Idiolect.MLX",
                code: (resp as? HTTPURLResponse)?.statusCode ?? -4,
                userInfo: [NSLocalizedDescriptionKey: "Idiolect-ASR 추론 실패: \(bodyStr)"]
            )
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        let text = (json["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let ms = json["latency_ms"] as? Double {
            lock.withLock { self.lastLatencyMs = ms }
            mlxLogger.info("Idiolect-ASR finished in \(ms, format: .fixed(precision: 1))ms (chars=\(text.count))")
        }
        return text
    }

    func cancel() {
        lock.withLock {
            self.streamCallback = nil
        }
    }

    // MARK: - One-Click Runtime & Model Installer (Zero Terminal Required)

    func cancelInstall() {
        let proc: Process? = lock.withLock {
            let p = self.installProcess
            self.installProcess = nil
            return p
        }
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    private static func resolveUvExecutable() -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let candidates: [URL] = [
            runtimeBaseDirectory.appendingPathComponent("bin/uv"),
            URL(fileURLWithPath: "/opt/homebrew/bin/uv"),
            URL(fileURLWithPath: "/usr/local/bin/uv"),
            home.appendingPathComponent(".local/bin/uv"),
            home.appendingPathComponent(".cargo/bin/uv"),
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private static func resolveSystemPython3() -> URL? {
        let fm = FileManager.default
        let candidates: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            URL(fileURLWithPath: "/usr/local/bin/python3"),
            URL(fileURLWithPath: "/Library/Frameworks/Python.framework/Versions/Current/bin/python3"),
            URL(fileURLWithPath: "/usr/bin/python3"),
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private func runInstallerSubprocess(
        executable: String,
        arguments: [String],
        extraEnv: [String: String] = [:]
    ) async throws -> String {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments

            var env = Self.sanitizedProcessEnvironment()
            let existingPath = env["PATH"] ?? "/usr/bin:/bin"
            let runtimeBin = Self.runtimeBaseDirectory.appendingPathComponent("bin").path
            env["PATH"] = "\(runtimeBin):/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
            env["HF_HUB_DISABLE_XET"] = "1"
            for (k, v) in extraEnv { env[k] = v }
            proc.environment = env

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            self.lock.withLock { self.installProcess = proc }

            proc.terminationHandler = { [weak self] p in
                self?.lock.withLock {
                    if self?.installProcess === p {
                        self?.installProcess = nil
                    }
                }
                let outData = pipe.fileHandleForReading.readDataToEndOfFile()
                let outText = String(data: outData, encoding: .utf8) ?? ""
                if p.terminationStatus == 0 {
                    continuation.resume(returning: outText)
                } else if p.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: CancellationError())
                } else {
                    let snippet = outText
                        .split(separator: "\n")
                        .suffix(2)
                        .joined(separator: "\n")
                    continuation.resume(throwing: NSError(
                        domain: "Idiolect.MLXInstall",
                        code: Int(p.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: snippet.isEmpty ? "설치 명령 실행 실패 (exit \(p.terminationStatus))" : snippet]
                    ))
                }
            }

            do {
                try proc.run()
            } catch {
                self.lock.withLock { self.installProcess = nil }
                continuation.resume(throwing: error)
            }
        }
    }

    private static func directoryBytes(_ dir: URL) -> Int64 {
        let fm = FileManager.default
        // Include hidden `.cache/huggingface/download/*.incomplete` files so live download progress updates smoothly.
        guard let enumerator = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: []
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               vals.isRegularFile == true,
               let sz = vals.fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    /// Installs the isolated Python MLX runtime (~/.Application Support/Idiolect/runtime/.venv)
    /// and downloads `Idiolect-ASR 0.6B Global v0.6 (8-bit, ~960 MB)` from Hugging Face.
    func installRuntimeAndModel(
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.runtimeBaseDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: Self.modelsBaseDirectory, withIntermediateDirectories: true)

        // Stop any running/stale daemon before repairing runtime or model files.
        onProgress(0.05, "기존 데몬 정리 중...")
        await stopDaemon()

        // Step 1: Ensure Python MLX runtime
        var pyURL = Self.resolvePythonExecutable()
        var runtimeReady = false
        if let existingPy = pyURL {
            onProgress(0.08, "런타임 환경 확인 중...")
            if (try? await runInstallerSubprocess(
                executable: existingPy.path,
                arguments: ["-c", "import mlx.core, mlx_audio, mlx_lm, idiolect, soundfile, huggingface_hub"]
            )) != nil {
                runtimeReady = true
            }
        }

        if !runtimeReady {
            let venvDir = Self.runtimeBaseDirectory.appendingPathComponent(".venv", isDirectory: true)
            let venvPy = venvDir.appendingPathComponent("bin/python")
            var uvURL = Self.resolveUvExecutable()

            if uvURL == nil {
                onProgress(0.10, "경량 패키지 관리자(uv) 준비 중...")
                let runtimeBin = Self.runtimeBaseDirectory.appendingPathComponent("bin", isDirectory: true)
                try fm.createDirectory(at: runtimeBin, withIntermediateDirectories: true)
                _ = try? await runInstallerSubprocess(
                    executable: "/bin/sh",
                    arguments: ["-c", "curl -LsSf https://astral.sh/uv/install.sh | sh"],
                    extraEnv: ["UV_UNMANAGED_INSTALL": runtimeBin.path]
                )
                uvURL = Self.resolveUvExecutable()
            }

            let packages = ["mlx-audio", "mlx-lm", "idiolect-core", "soundfile", "huggingface_hub"]
            if let uv = uvURL {
                onProgress(0.18, "Python 3.12 격리 환경 생성 중...")
                if !fm.isExecutableFile(atPath: venvPy.path) {
                    _ = try await runInstallerSubprocess(
                        executable: uv.path,
                        arguments: ["venv", "--python", "3.12", venvDir.path]
                    )
                }
                onProgress(0.28, "MLX · Audio RAG 런타임 패키지 설치 중...")
                _ = try await runInstallerSubprocess(
                    executable: uv.path,
                    arguments: ["pip", "install", "--python", venvPy.path] + packages
                )
                pyURL = venvPy
            } else if let sysPy = Self.resolveSystemPython3() {
                onProgress(0.18, "Python 격리 환경 생성 중...")
                if !fm.isExecutableFile(atPath: venvPy.path) {
                    _ = try await runInstallerSubprocess(
                        executable: sysPy.path,
                        arguments: ["-m", "venv", venvDir.path]
                    )
                }
                onProgress(0.28, "MLX · Audio RAG 런타임 패키지 설치 중...")
                _ = try await runInstallerSubprocess(
                    executable: venvPy.path,
                    arguments: ["-m", "pip", "install", "--upgrade", "pip"]
                )
                _ = try await runInstallerSubprocess(
                    executable: venvPy.path,
                    arguments: ["-m", "pip", "install"] + packages
                )
                pyURL = venvPy
            } else {
                throw NSError(
                    domain: "Idiolect.MLXInstall",
                    code: -10,
                    userInfo: [NSLocalizedDescriptionKey: "Python 3 또는 uv를 찾을 수 없습니다. 네트워크 연결을 확인한 뒤 다시 시도해 주세요."]
                )
            }
        }

        guard let pythonExec = pyURL, fm.isExecutableFile(atPath: pythonExec.path) else {
            throw NSError(
                domain: "Idiolect.MLXInstall",
                code: -11,
                userInfo: [NSLocalizedDescriptionKey: "Python MLX 런타임 준비에 실패했습니다."]
            )
        }

        // Step 2: Download Idiolect-ASR 0.6B Global v0.6 (8-bit, ~960 MB) if the managed copy is missing
        // (a stray dev/export copy elsewhere must not suppress the download).
        if !Self.hasManagedModel {
            let targetDir = Self.targetModelDirectory
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let repoId = lock.withLock { self.config.hfRepoId }
            onProgress(0.45, "Idiolect-ASR 0.6B 모델 다운로드 시작 (~960 MB)...")

            let expectedBytes: Double = 960.0 * 1024.0 * 1024.0
            let monitorTask = Task.detached(priority: .utility) {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { break }
                    let bytes = Self.directoryBytes(targetDir)
                    let mb = Int(Double(bytes) / (1024.0 * 1024.0))
                    let frac = min(0.98, Double(bytes) / expectedBytes)
                    let overall = 0.45 + frac * 0.50
                    if mb > 0 {
                        onProgress(overall, "모델 다운로드 중 · \(mb) / 960 MB")
                    }
                }
            }
            defer { monitorTask.cancel() }

            let downloadScript = """
            import sys
            from huggingface_hub import snapshot_download
            snapshot_download(repo_id=sys.argv[1], local_dir=sys.argv[2])
            """
            _ = try await runInstallerSubprocess(
                executable: pythonExec.path,
                arguments: ["-c", downloadScript, repoId, targetDir.path],
                extraEnv: ["HF_HUB_DISABLE_XET": "1"]
            )
        }

        guard Self.hasManagedModel || Self.resolveModelDirectory() != nil else {
            throw NSError(
                domain: "Idiolect.MLXInstall",
                code: -12,
                userInfo: [NSLocalizedDescriptionKey: "모델 파일(model.safetensors / config.json) 검증에 실패했습니다."]
            )
        }

        lock.withLock { self.cachedPythonVerify = nil }
        onProgress(0.98, "설치 완료 · 엔진 활성화 중...")
    }
}
