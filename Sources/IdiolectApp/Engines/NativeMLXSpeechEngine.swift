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

    private let dylibHandle: UnsafeMutableRawPointer
    private let fnLoad: FnLoad
    private let fnFree: FnFree
    private let fnEncode: FnEncode
    private let fnFreeFloats: FnFreeFloats
    private let fnDecode: FnDecode
    private let fnFreeStr: FnFreeStr

    private var enginePtr: OpaquePointer?
    private var loadedModelDir: String = ""
    private let lock = NSLock()
    private let harness: RustPersonalHarnessHandle?

    static var defaultRuntimeDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Idiolect/runtime/mlx", isDirectory: true)
    }

    static func locateDylibPath() -> String? {
        let candidates: [String] = [
            defaultRuntimeDirectory.appendingPathComponent("libidiolect_mlx.dylib").path,
            Bundle.main.resourceURL?.appendingPathComponent("libidiolect_mlx.dylib").path ?? "",
        ]
        for path in candidates where !path.isEmpty && FileManager.default.fileExists(atPath: path) {
            return path
        }
        return nil
    }

    init?(twoTowerNPZPath: String? = nil) {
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
        self.harness = RustPersonalHarnessHandle(twoTowerNPZPath: twoTowerNPZPath)
    }

    deinit {
        if let ptr = enginePtr {
            fnFree(ptr)
        }
        dlclose(dylibHandle)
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
}
