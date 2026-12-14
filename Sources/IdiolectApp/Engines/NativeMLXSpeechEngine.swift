import Darwin
import Foundation

/// Dedicated single OS thread (`Foundation.Thread`) so Apple's `libmlx.dylib` thread-local
/// Metal/CPU streams always run on the exact same pthread (GCD queues hop across pthreads).
private final class DedicatedMLXThread: @unchecked Sendable {
    private let cond = NSCondition()
    private var queue: [() -> Void] = []
    private var stopped = false
    private var thread: Thread?

    init() {
        let t = Thread { [weak self] in
            self?.runLoop()
        }
        t.name = "com.leejongmin.idiolect.native-mlx"
        t.qualityOfService = .userInitiated
        self.thread = t
        t.start()
    }

    deinit {
        cond.lock()
        stopped = true
        cond.signal()
        cond.unlock()
    }

    private func runLoop() {
        while true {
            cond.lock()
            while queue.isEmpty && !stopped {
                cond.wait()
            }
            if stopped && queue.isEmpty {
                cond.unlock()
                return
            }
            let work = queue.removeFirst()
            cond.unlock()
            work()
        }
    }

    func sync<T>(_ body: @escaping () -> T) -> T {
        let done = NSCondition()
        var result: T?
        cond.lock()
        queue.append {
            let r = body()
            done.lock()
            result = r
            done.signal()
            done.unlock()
        }
        cond.signal()
        cond.unlock()

        done.lock()
        while result == nil {
            done.wait()
        }
        let out = result!
        done.unlock()
        return out
    }
}

/// Zero-Python Native MLX + Rust PersonalHarness Speech Engine.
///
/// Dynamically loads `libidiolect_mlx.dylib` (which links Apple's `libmlx.dylib` + `mlx.metallib`)
/// via `dlopen` so the app binary stays lightweight (~10 MB) and never crashes on Macs
/// that haven't downloaded the local MLX runtime yet.
///
/// Pipeline (100% in-process, zero HTTP, zero Python):
///   1. `idiolect_mlx_encode_audio` -> `[T, 1024]` audio features on Metal GPU
///   2. `RustPersonalHarnessHandle.retrieve` -> `Two-Tower v0.3` + `AcousticRAG K=3` + `OnlineFM` (`<1.2ms`)
///   3. `idiolect_mlx_decode_features` -> 28-layer 8-bit Qwen3 decoder (`~80ms`)
///   4. `RustPersonalHarnessHandle.postRescue` -> audio-phonetic dual-verified rescue (`0.038ms`)
final class NativeMLXSpeechEngine: @unchecked Sendable {
    private typealias FnLoad = @convention(c) (UnsafePointer<CChar>?) -> OpaquePointer?
    private typealias FnFree = @convention(c) (OpaquePointer?) -> Void
    private typealias FnEncode = @convention(c) (OpaquePointer?, UnsafePointer<Float>?, Int, UnsafeMutablePointer<Int>?) -> UnsafeMutablePointer<Float>?
    private typealias FnFreeFloats = @convention(c) (UnsafeMutablePointer<Float>?) -> Void
    private typealias FnDecode = @convention(c) (OpaquePointer?, UnsafePointer<Float>?, Int, UnsafePointer<CChar>?, UnsafePointer<CChar>?, Int32) -> UnsafeMutablePointer<CChar>?
    private typealias FnFreeStr = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
    private typealias FnSetLora = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Float) -> Int32
    private typealias FnGecLoad = @convention(c) (UnsafePointer<CChar>?) -> OpaquePointer?
    private typealias FnGecFree = @convention(c) (OpaquePointer?) -> Void
    private typealias FnGecRefine = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Int32) -> UnsafeMutablePointer<CChar>?

    private let dylibHandle: UnsafeMutableRawPointer
    private let fnLoad: FnLoad
    private let fnFree: FnFree
    private let fnEncode: FnEncode
    private let fnFreeFloats: FnFreeFloats
    private let fnDecode: FnDecode
    private let fnFreeStr: FnFreeStr
    private let fnSetLora: FnSetLora?
    private let fnGecLoad: FnGecLoad?
    private let fnGecFree: FnGecFree?
    private let fnGecRefine: FnGecRefine?

    private var enginePtr: OpaquePointer?
    private var loadedModelDir: String = ""
    private var gecPtr: OpaquePointer?
    private var loadedGecDir: String = ""
    private let worker = DedicatedMLXThread()
    private let harness: RustPersonalHarnessHandle?
    private let harnessStatePath: String

    static var defaultRuntimeDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Idiolect/runtime/mlx", isDirectory: true)
    }

    static var defaultHarnessStateURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Idiolect/personal_lora/rust_harness_state.bin")
    }

    static func locateTwoTowerNPZPath() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("qwen_two_tower_v0.3.npz").path)
            candidates.append(res.appendingPathComponent("qwen_two_tower_v0.1.npz").path)
        }
        candidates.append(defaultRuntimeDirectory.appendingPathComponent("qwen_two_tower_v0.3.npz").path)
        if Bundle.main.bundleURL.pathExtension != "app" {
            let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
            candidates.append(cwd.appendingPathComponent("training/idiolect-asr/checkpoints/qwen_two_tower_v0.3.npz").path)
        }
        return candidates.first { fm.fileExists(atPath: $0) }
    }

    static func locateVerbatimLoRAPath() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("verbatim_lora.safetensors").path)
        }
        candidates.append(
            IdiolectMLXSpeechEngine.targetModelDirectory
                .appendingPathComponent("adapters/verbatim_lora.safetensors").path
        )
        candidates.append(defaultRuntimeDirectory.appendingPathComponent("verbatim_lora.safetensors").path)
        if Bundle.main.bundleURL.pathExtension != "app" {
            let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
            candidates.append(cwd.appendingPathComponent("training/idiolect-asr/checkpoints/lora_verbatim_v0.8.safetensors").path)
        }
        return candidates.first { fm.fileExists(atPath: $0) }
    }

    static var defaultGecModelDirectory: URL {
        IdiolectMLXSpeechEngine.modelsBaseDirectory.appendingPathComponent("ko-grammar-distil-8bit", isDirectory: true)
    }

    static func locateGecModelDirectory() -> String? {
        let dir = defaultGecModelDirectory
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.appendingPathComponent("model.safetensors").path),
           fm.fileExists(atPath: dir.appendingPathComponent("vocab.json").path),
           fm.fileExists(atPath: dir.appendingPathComponent("merges.txt").path) {
            return dir.path
        }
        return nil
    }

    static func locateDylibPath() -> String? {
        let fm = FileManager.default
        let runtimeDir = defaultRuntimeDirectory
        let libmlxInRuntime = runtimeDir.appendingPathComponent("libmlx.dylib").path
        let libjacclInRuntime = runtimeDir.appendingPathComponent("libjaccl.dylib").path
        let metallibInRuntime = runtimeDir.appendingPathComponent("mlx.metallib").path
        guard fm.fileExists(atPath: libmlxInRuntime),
              fm.fileExists(atPath: libjacclInRuntime),
              fm.fileExists(atPath: metallibInRuntime) else {
            return nil
        }

        let runtimeDylib = runtimeDir.appendingPathComponent("libidiolect_mlx.dylib").path
        if fm.fileExists(atPath: runtimeDylib) {
            return runtimeDylib
        }

        // If bundled inside .app/Contents/Resources, stage it next to libmlx.dylib so @loader_path resolves cleanly.
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("libidiolect_mlx.dylib"),
           fm.fileExists(atPath: bundled.path) {
            try? fm.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
            let dest = runtimeDir.appendingPathComponent("libidiolect_mlx.dylib")
            if !fm.fileExists(atPath: dest.path) {
                try? fm.copyItem(at: bundled, to: dest)
            }
            if fm.fileExists(atPath: dest.path) {
                return dest.path
            }
        }
        return nil
    }

    static var isRuntimeAvailable: Bool {
        locateDylibPath() != nil
    }

    init?(twoTowerNPZPath: String? = nil, statePath: String? = nil) {
        guard let dylibPath = Self.locateDylibPath(),
              let h = dlopen(dylibPath, RTLD_NOW | RTLD_LOCAL)
        else {
            return nil
        }
        guard let pLoad = dlsym(h, "idiolect_mlx_load"),
              let pFree = dlsym(h, "idiolect_mlx_free"),
              let pEncode = dlsym(h, "idiolect_mlx_encode_audio"),
              let pFreeFloats = dlsym(h, "idiolect_mlx_free_floats"),
              let pDecode = dlsym(h, "idiolect_mlx_decode_features"),
              let pFreeStr = dlsym(h, "idiolect_mlx_free_str")
        else {
            dlclose(h)
            return nil
        }

        self.dylibHandle = h
        self.fnLoad = unsafeBitCast(pLoad, to: FnLoad.self)
        self.fnFree = unsafeBitCast(pFree, to: FnFree.self)
        self.fnEncode = unsafeBitCast(pEncode, to: FnEncode.self)
        self.fnFreeFloats = unsafeBitCast(pFreeFloats, to: FnFreeFloats.self)
        self.fnDecode = unsafeBitCast(pDecode, to: FnDecode.self)
        self.fnFreeStr = unsafeBitCast(pFreeStr, to: FnFreeStr.self)
        if let pSetLora = dlsym(h, "idiolect_mlx_set_lora") {
            self.fnSetLora = unsafeBitCast(pSetLora, to: FnSetLora.self)
        } else {
            self.fnSetLora = nil
        }
        if let pGecLoad = dlsym(h, "idiolect_gec_load"),
           let pGecFree = dlsym(h, "idiolect_gec_free"),
           let pGecRefine = dlsym(h, "idiolect_gec_refine") {
            self.fnGecLoad = unsafeBitCast(pGecLoad, to: FnGecLoad.self)
            self.fnGecFree = unsafeBitCast(pGecFree, to: FnGecFree.self)
            self.fnGecRefine = unsafeBitCast(pGecRefine, to: FnGecRefine.self)
        } else {
            self.fnGecLoad = nil
            self.fnGecFree = nil
            self.fnGecRefine = nil
        }

        let resolvedNPZ = twoTowerNPZPath ?? Self.locateTwoTowerNPZPath()
        let resolvedState = statePath ?? Self.defaultHarnessStateURL.path
        self.harnessStatePath = resolvedState
        self.harness = RustPersonalHarnessHandle(twoTowerNPZPath: resolvedNPZ)
        if FileManager.default.fileExists(atPath: resolvedState) {
            _ = self.harness?.load(from: resolvedState)
        }
    }

    deinit {
        let ptr = enginePtr
        let freeFn = fnFree
        let gPtr = gecPtr
        let gFreeFn = fnGecFree
        if ptr != nil || gPtr != nil {
            worker.sync {
                if let ptr { freeFn(ptr) }
                if let gPtr, let gFreeFn { gFreeFn(gPtr) }
            }
        }
        dlclose(dylibHandle)
    }

    var isModelLoaded: Bool {
        worker.sync { self.enginePtr != nil }
    }

    var uniqueTermCount: Int {
        harness?.stats().uniqueTerms ?? 0
    }

    func unloadModel() {
        worker.sync {
            if let old = self.enginePtr {
                self.fnFree(old)
                self.enginePtr = nil
                self.loadedModelDir = ""
            }
            if let oldGec = self.gecPtr, let gFree = self.fnGecFree {
                gFree(oldGec)
                self.gecPtr = nil
                self.loadedGecDir = ""
            }
        }
    }

    func ensureModelLoaded(modelDir: String) -> Bool {
        worker.sync {
            if self.enginePtr != nil && self.loadedModelDir == modelDir {
                return true
            }
            if let old = self.enginePtr {
                self.fnFree(old)
                self.enginePtr = nil
            }
            guard let ptr = modelDir.withCString({ self.fnLoad($0) }) else {
                return false
            }
            self.enginePtr = ptr
            self.loadedModelDir = modelDir
            return true
        }
    }

    /// Full native in-process transcription:
    ///   AudioEncoder (Metal) -> Rust PersonalHarness (Two-Tower + AcousticRAG + FM) -> 8-bit Decoder -> Rust Post-Rescue
    func transcribe(
        pcm16k: [Float],
        modelDir: String,
        language: String = "Korean",
        mode: String = "clean",
        vocabPool: [String] = [],
        appBundleId: String = "",
        maxTokens: Int32 = 192,
        koreanSpellCheck: Bool = false
    ) -> (text: String, audioMatchedTerms: [String], rescuedCount: Int)? {
        guard !pcm16k.isEmpty else { return nil }

        return worker.sync {
            if self.enginePtr == nil || self.loadedModelDir != modelDir {
                if let old = self.enginePtr {
                    self.fnFree(old)
                    self.enginePtr = nil
                }
                guard let loaded = modelDir.withCString({ self.fnLoad($0) }) else {
                    return nil
                }
                self.enginePtr = loaded
                self.loadedModelDir = modelDir
            }
            guard let ptr = self.enginePtr else { return nil }
            var frames: Int = 0
            guard let afPtr = pcm16k.withUnsafeBufferPointer({ buf in
                self.fnEncode(ptr, buf.baseAddress, pcm16k.count, &frames)
            }), frames > 0 else {
                return nil
            }
            defer { self.fnFreeFloats(afPtr) }

            let totalFloats = frames * 1024
            let afArray = Array(UnsafeBufferPointer(start: afPtr, count: totalFloats))

            // 2. Rust PersonalHarness retrieval (<1.2ms, zero Python)
            var hints: [String] = []
            var audioMatched: [String] = []
            if let h = self.harness, !vocabPool.isEmpty {
                let res = h.retrieve(
                    audioFeatures: afArray,
                    frames: frames,
                    dim: 1024,
                    vocabPool: vocabPool,
                    app: appBundleId,
                    lang: language,
                    topK: 4
                )
                hints = res.vocabHints
                audioMatched = res.audioMatched
            }

            let sysPrompt: String
            if hints.isEmpty {
                sysPrompt = "mode=\(mode)"
            } else {
                sysPrompt = "mode=\(mode) | vocab=\(hints.joined(separator: ", "))"
            }

            // 2.5 Dynamically toggle verbatim LoRA adapter (<5ms, zero model reload)
            if let setLora = self.fnSetLora {
                if mode == "verbatim", let loraPath = Self.locateVerbatimLoRAPath() {
                    _ = loraPath.withCString { setLora(ptr, $0, 1.0) }
                } else {
                    _ = "".withCString { setLora(ptr, $0, 1.0) }
                }
            }

            // 3. 28-layer 8-bit Qwen3 decode on Metal GPU
            guard let cText = language.withCString({ cLang in
                sysPrompt.withCString { cSp in
                    self.fnDecode(ptr, afPtr, frames, cLang, cSp, maxTokens)
                }
            }) else {
                return nil
            }
            defer { self.fnFreeStr(cText) }
            let rawDecoded = String(cString: cText).trimmingCharacters(in: .whitespacesAndNewlines)

            // 4. Rust Audio-Phonetic Dual-Verified Post-Rescue (0.038ms)
            var finalText = rawDecoded
            var rescuedCount = 0
            if !audioMatched.isEmpty {
                let rescued = RustPersonalHarnessHandle.postRescue(text: finalText, audioMatchedHits: audioMatched)
                finalText = rescued.text
                rescuedCount = rescued.rescued
            }

            // 5. Optional lightweight Native MLX Korean BART GEC (~28ms on Metal GPU, zero Python)
            if koreanSpellCheck && mode == "clean" && language == "Korean",
               finalText.count >= 2 && finalText.count <= 240,
               finalText.unicodeScalars.contains(where: { $0.value >= 0xAC00 && $0.value <= 0xD7A3 }),
               let gLoad = self.fnGecLoad, let gRefine = self.fnGecRefine,
               let gecDir = Self.locateGecModelDirectory() {
                if self.gecPtr == nil || self.loadedGecDir != gecDir {
                    if let oldGec = self.gecPtr, let gFree = self.fnGecFree {
                        gFree(oldGec)
                        self.gecPtr = nil
                    }
                    if let loadedGec = gecDir.withCString({ gLoad($0) }) {
                        self.gecPtr = loadedGec
                        self.loadedGecDir = gecDir
                    }
                }
                if let gPtr = self.gecPtr,
                   let cRefined = finalText.withCString({ gRefine(gPtr, $0, 128) }) {
                    defer { self.fnFreeStr(cRefined) }
                    let refined = String(cString: cRefined).trimmingCharacters(in: .whitespacesAndNewlines)
                    // Non-rewriting length guardrail so GEC never truncates or hallucinates
                    let ratio = Double(refined.count) / Double(max(1, finalText.count))
                    if !refined.isEmpty && ratio >= 0.75 && ratio <= 1.25 {
                        finalText = refined
                    }
                }
            }
            return (finalText, audioMatched, rescuedCount)
        }
    }

    /// In-process online personalization (Positive Pull + Contrastive Push + AcousticRAG K=3 + OnlineFM)
    /// with persistent disk save (`rust_harness_state.bin`). Zero Python required.
    @discardableResult
    func learn(
        pcm16k: [Float],
        modelDir: String,
        text: String,
        terms: [String],
        isCorrection: Bool,
        misheardTerm: String = "",
        appBundleId: String = "",
        language: String = "Korean"
    ) -> (acousticVectors: Int, uniqueTerms: Int)? {
        guard !pcm16k.isEmpty, let h = harness else { return nil }
        let targetTerms = terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !targetTerms.isEmpty else { return nil }

        return worker.sync {
            if self.enginePtr == nil || self.loadedModelDir != modelDir {
                if let old = self.enginePtr {
                    self.fnFree(old)
                    self.enginePtr = nil
                }
                guard let loaded = modelDir.withCString({ self.fnLoad($0) }) else {
                    return nil
                }
                self.enginePtr = loaded
                self.loadedModelDir = modelDir
            }
            guard let ptr = self.enginePtr else { return nil }
            var frames: Int = 0
            guard let afPtr = pcm16k.withUnsafeBufferPointer({ buf in
                self.fnEncode(ptr, buf.baseAddress, pcm16k.count, &frames)
            }), frames > 0 else {
                return nil
            }
            defer { self.fnFreeFloats(afPtr) }

            let afArray = Array(UnsafeBufferPointer(start: afPtr, count: frames * 1024))
            h.learn(
                audioFeatures: afArray,
                frames: frames,
                dim: 1024,
                text: text,
                terms: targetTerms,
                isCorrection: isCorrection,
                misheardTerm: misheardTerm,
                app: appBundleId,
                lang: language
            )
            _ = h.save(to: self.harnessStatePath)
            let st = h.stats()
            return (st.acousticVectors, st.uniqueTerms)
        }
    }

    func ragMap() -> AcousticRAGMapResponse? {
        guard let data = harness?.ragMapJSON() else { return nil }
        return try? JSONDecoder().decode(AcousticRAGMapResponse.self, from: data)
    }

    func clearMemory() {
        harness?.clear()
        try? FileManager.default.removeItem(atPath: harnessStatePath)
    }

    /// Saves the current Rust PersonalHarness memory state to disk and returns the formatted timestamp.
    func syncPersonalMemory() -> String {
        _ = harness?.save(to: harnessStatePath)
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: Date())
    }

    var lastAdaptedAtLabel: String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: harnessStatePath),
              let modDate = attrs[.modificationDate] as? Date else {
            return ""
        }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: modDate)
    }
}
