import AppKit
@preconcurrency import ApplicationServices
import Foundation
import OSLog

private let postEditLogger = Logger(subsystem: "com.leejongmin.idiolect", category: "postedit")

@MainActor
final class PostEditWatcher {
    private var activeTask: Task<Void, Never>?

    func cancelPending() {
        activeTask?.cancel()
        activeTask = nil
    }

    /// Watches an external Accessibility field or an in-app text provider for up to 14 seconds
    /// after dictation injection. Retries baseline acquisition briefly for async Electron/web editors,
    /// then waits for 2.0s of editing stillness before comparing ONCE against immutable `injectedText`.
    func watch(
        injectedText: String,
        anchor: OriginTargetAnchor,
        outcome: InjectionOutcome,
        localValueProvider: (@MainActor () -> String?)? = nil,
        onDetectedEdit: @escaping @MainActor (_ injected: String, _ edited: String, _ anchor: OriginTargetAnchor) -> Void
    ) {
        cancelPending()
        let injectedTrimmed = injectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !injectedTrimmed.isEmpty else { return }

        activeTask = Task { @MainActor [weak self] in
            guard self != nil else { return }

            var targetEl = outcome.targetElement
            var resolvedBaseline: String? = outcome.postInjectionValue ?? localValueProvider?()
            var resolvedRange: NSRange? = outcome.insertedRange
                ?? resolvedBaseline.flatMap { Self.resolveRange(in: $0, preValue: outcome.preInjectionValue, insertedText: injectedText) }

            // Retry baseline acquisition up to 6 x 120ms for async Electron/web AX DOM reflection
            if resolvedBaseline == nil || resolvedBaseline?.isEmpty == true || resolvedRange == nil {
                for attempt in 0..<6 {
                    if attempt > 0 {
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    guard !Task.isCancelled else { return }
                    if let localVal = localValueProvider?(),
                       !localVal.isEmpty,
                       let r = Self.resolveRange(in: localVal, preValue: outcome.preInjectionValue, insertedText: injectedText) {
                        resolvedBaseline = localVal
                        resolvedRange = r
                        break
                    }
                    let refreshed = anchor.refreshedFocusedElementAndValue()
                    if let val = refreshed.value, !val.isEmpty,
                       let r = Self.resolveRange(in: val, preValue: outcome.preInjectionValue, insertedText: injectedText) {
                        targetEl = refreshed.element ?? targetEl
                        resolvedBaseline = val
                        resolvedRange = r
                        break
                    }
                }
            }

            guard let baselineValue = resolvedBaseline,
                  !baselineValue.isEmpty,
                  let initialRange = resolvedRange else {
                let rawLen = resolvedBaseline?.count ?? -1
                postEditLogger.info("PostEditWatcher skipped: AX baseline unavailable for bundle=\(anchor.bundleId ?? "nil", privacy: .public), rawLen=\(rawLen), hasRange=\(resolvedRange != nil)")
                return
            }

            let nsBaseline = baselineValue as NSString
            guard initialRange.location >= 0,
                  initialRange.location + initialRange.length <= nsBaseline.length else {
                return
            }

            let prefixContext = nsBaseline.substring(to: initialRange.location)
            let suffixContext = nsBaseline.substring(from: initialRange.location + initialRange.length)
            postEditLogger.info("PostEditWatcher armed: bundle=\(anchor.bundleId ?? "nil"), baselineLen=\(baselineValue.count)")

            var latestCandidate: String?
            var lastValueSeen = baselineValue
            var stableTicks = 0
            let maxTicks = 35 // ~14s at 400ms interval

            for _ in 0..<maxTicks {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }

                let currentVal: String? = localValueProvider?() ?? Self.readValue(anchor: anchor, element: targetEl)
                guard let currentVal else {
                    if let pending = latestCandidate, Self.isReadyToCommit(candidate: pending, original: injectedTrimmed) {
                        postEditLogger.info("PostEditWatcher commit (field closed): \(injectedTrimmed) -> \(pending)")
                        onDetectedEdit(injectedTrimmed, pending, anchor)
                    }
                    return
                }

                // Messenger Enter-to-send clears the input box right after user edited a word
                if currentVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let pending = latestCandidate, Self.isReadyToCommit(candidate: pending, original: injectedTrimmed) {
                    postEditLogger.info("PostEditWatcher commit (Enter-to-send cleared): \(injectedTrimmed) -> \(pending)")
                    onDetectedEdit(injectedTrimmed, pending, anchor)
                    return
                }

                if currentVal == lastValueSeen {
                    if let pending = latestCandidate {
                        stableTicks += 1
                        // 2.0s stillness (5 * 400ms) ensures IME composition & backspacing finished
                        if stableTicks >= 5 && Self.isReadyToCommit(candidate: pending, original: injectedTrimmed) {
                            postEditLogger.info("PostEditWatcher commit (settled): \(injectedTrimmed) -> \(pending)")
                            onDetectedEdit(injectedTrimmed, pending, anchor)
                            return
                        }
                    }
                    continue
                }

                lastValueSeen = currentVal
                stableTicks = 0

                if let extracted = Self.extractEditedSpan(
                    currentValue: currentVal,
                    prefixContext: prefixContext,
                    suffixContext: suffixContext,
                    injectedText: injectedTrimmed
                ) {
                    let trimmed = extracted.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && trimmed != injectedTrimmed {
                        latestCandidate = trimmed
                    } else if trimmed == injectedTrimmed {
                        latestCandidate = nil
                    }
                }
            }

            if let pending = latestCandidate, Self.isReadyToCommit(candidate: pending, original: injectedTrimmed) {
                postEditLogger.info("PostEditWatcher commit (timeout): \(injectedTrimmed) -> \(pending)")
                onDetectedEdit(injectedTrimmed, pending, anchor)
            }
        }
    }

    private static func resolveRange(in baselineValue: String, preValue: String?, insertedText: String) -> NSRange? {
        if let preValue,
           let diffRange = Self.inferInsertedRangeFromDiff(preValue: preValue, postValue: baselineValue, insertedText: insertedText) {
            return diffRange
        }
        let r = (baselineValue as NSString).range(of: insertedText, options: .backwards)
        return r.location == NSNotFound ? nil : r
    }

    static func isReadyToCommit(candidate: String, original: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != original else { return false }

        // Reject incomplete Hangul Jamo still in IME composition
        for scalar in trimmed.unicodeScalars {
            if (0x3131...0x318E).contains(scalar.value) || (0x1100...0x11FF).contains(scalar.value) {
                return false
            }
        }
        return true
    }

    private static func readValue(anchor: OriginTargetAnchor, element: AXUIElement?) -> String? {
        if let el = element, let str = OriginTargetAnchor.readText(from: el) {
            return str
        }
        return anchor.currentElementValue()
    }

    static func inferInsertedRangeFromDiff(
        preValue: String,
        postValue: String,
        insertedText: String
    ) -> NSRange? {
        let preNS = preValue as NSString
        let postNS = postValue as NSString
        let preLen = preNS.length
        let postLen = postNS.length
        guard postLen >= preLen else { return nil }

        var prefix = 0
        while prefix < preLen && prefix < postLen && preNS.character(at: prefix) == postNS.character(at: prefix) {
            prefix += 1
        }

        var suffix = 0
        while (prefix + suffix) < preLen
            && (prefix + suffix) < postLen
            && preNS.character(at: preLen - 1 - suffix) == postNS.character(at: postLen - 1 - suffix) {
            suffix += 1
        }

        let candidateLen = postLen - prefix - suffix
        let insLen = (insertedText as NSString).length
        guard candidateLen >= insLen else { return nil }

        let middle = postNS.substring(with: NSRange(location: prefix, length: candidateLen))
        let inner = (middle as NSString).range(of: insertedText)
        guard inner.location != NSNotFound else { return nil }
        return NSRange(location: prefix + inner.location, length: insLen)
    }

    static func extractEditedSpan(
        currentValue: String,
        prefixContext: String,
        suffixContext: String,
        injectedText: String = ""
    ) -> String? {
        guard currentValue.hasPrefix(prefixContext), currentValue.hasSuffix(suffixContext) else {
            return nil
        }
        let startIdx = currentValue.index(currentValue.startIndex, offsetBy: prefixContext.count)
        let endOffset = currentValue.count - suffixContext.count
        guard endOffset >= prefixContext.count else { return nil }
        let endIdx = currentValue.index(currentValue.startIndex, offsetBy: endOffset)
        let rawSpan = String(currentValue[startIdx..<endIdx])

        if suffixContext.isEmpty && !injectedText.isEmpty {
            return trimTrailingContinuation(rawSpan: rawSpan, injectedText: injectedText)
        }
        return rawSpan
    }

    private static func trimTrailingContinuation(rawSpan: String, injectedText: String) -> String {
        let injectedWords = injectedText.split(whereSeparator: \.isWhitespace).map(String.init)
        let spanWords = rawSpan.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !injectedWords.isEmpty, spanWords.count > injectedWords.count + 1 else {
            return rawSpan
        }

        if let lastInjected = injectedWords.last,
           let anchorIdx = spanWords.lastIndex(of: lastInjected),
           anchorIdx >= injectedWords.count - 1,
           anchorIdx + 1 < spanWords.count {
            return spanWords[0...anchorIdx].joined(separator: " ")
        }

        return spanWords.prefix(injectedWords.count + 1).joined(separator: " ")
    }
}
