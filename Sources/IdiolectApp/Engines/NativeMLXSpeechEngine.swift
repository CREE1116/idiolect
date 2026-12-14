import Darwin
import Foundation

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

    private let dylibHandle: UnsafeMutableRawPointer
    private let fnLoad: FnLoad
    private let fnFree: FnFree
    private let fnEncode: FnEncode
    private let fnFreeFloats: FnFreeFloats
    private let fnDecode: FnDecode
    private let fnFreeStr: FnFreeStr
    private let fnSetLora: FnSetLora?

    private var enginePtr: OpaquePointer?
    private var loadedModelDir: String = ""
    private let lock = NSLock()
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

        let resolvedNPZ = twoTowerNPZPath ?? Self.locateTwoTowerNPZPath()
        let resolvedState = statePath ?? Self.defaultHarnessStateURL.path
        self.harnessStatePath = resolvedState
        self.harness = RustPersonalHarnessHandle(twoTowerNPZPath: resolvedNPZ)
        if FileManager.default.fileExists(atPath: resolvedState) {
            _ = self.harness?.load(from: resolvedState)
        }
    }

    deinit {
        if let ptr = enginePtr {
            fnFree(ptr)
        }
        dlclose(dylibHandle)
    }

    var isModelLoaded: Bool {
        lock.withLock { enginePtr != nil }
    }

    var uniqueTermCount: Int {
        harness?.stats().uniqueTerms ?? 0
    }

    func unloadModel() {
        lock.withLock {
            if let old = enginePtr {
                fnFree(old)
                enginePtr = nil
                loadedModelDir = ""
            }
        }
    }

    func ensureModelLoaded(modelDir: String) -> Bool {
        lock.withLock {
            if enginePtr != nil && loadedModelDir == modelDir {
                return true
            }
            if let old = enginePtr {
                fnFree(old)
                enginePtr = nil
            }
            guard let ptr = modelDir.withCString({ fnLoad($0) }) else {
                return false
            }
            enginePtr = ptr
            loadedModelDir = modelDir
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
        maxTokens: Int32 = 192
    ) -> (text: String, audioMatchedTerms: [String], rescuedCount: Int)? {
        guard !pcm16k.isEmpty, ensureModelLoaded(modelDir: modelDir) else { return nil }

        return lock.withLock {
            guard let ptr = enginePtr else { return nil }
            var frames: Int = 0
            guard let afPtr = pcm16k.withUnsafeBufferPointer({ buf in
                fnEncode(ptr, buf.baseAddress, pcm16k.count, &frames)
            }), frames > 0 else {
                return nil
            }
            defer { fnFreeFloats(afPtr) }

            let totalFloats = frames * 1024
            let afArray = Array(UnsafeBufferPointer(start: afPtr, count: totalFloats))

            // 2. Rust PersonalHarness retrieval (<1.2ms, zero Python)
            var hints: [String] = []
            var audioMatched: [String] = []
            if let h = harness, !vocabPool.isEmpty {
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
            if let setLora = fnSetLora {
                if mode == "verbatim", let loraPath = Self.locateVerbatimLoRAPath() {
                    _ = loraPath.withCString { setLora(ptr, $0, 1.0) }
                } else {
                    _ = "".withCString { setLora(ptr, $0, 1.0) }
                }
            }

            // 3. 28-layer 8-bit Qwen3 decode on Metal GPU
            guard let cText = language.withCString({ cLang in
                sysPrompt.withCString { cSp in
                    fnDecode(ptr, afPtr, frames, cLang, cSp, maxTokens)
                }
            }) else {
                return nil
            }
            defer { fnFreeStr(cText) }
            let rawDecoded = String(cString: cText).trimmingCharacters(in: .whitespacesAndNewlines)

            // 4. Rust Audio-Phonetic Dual-Verified Post-Rescue (0.038ms)
            if !audioMatched.isEmpty {
                let rescued = RustPersonalHarnessHandle.postRescue(text: rawDecoded, audioMatchedHits: audioMatched)
                return (rescued.text, audioMatched, rescued.rescued)
            }
            return (rawDecoded, audioMatched, 0)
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
        guard !pcm16k.isEmpty, let h = harness, ensureModelLoaded(modelDir: modelDir) else { return nil }
        let targetTerms = terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !targetTerms.isEmpty else { return nil }

        return lock.withLock {
            guard let ptr = enginePtr else { return nil }
            var frames: Int = 0
            guard let afPtr = pcm16k.withUnsafeBufferPointer({ buf in
                fnEncode(ptr, buf.baseAddress, pcm16k.count, &frames)
            }), frames > 0 else {
                return nil
            }
            defer { fnFreeFloats(afPtr) }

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
            _ = h.save(to: harnessStatePath)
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
}
