//
//  Lemmatizer.swift
//  LearnWords
//
//  The app's one lemmatiser — a thin wrapper over `NLTagger`'s `.lemma` scheme,
//  shared by the answer judge (`match3`) and shared-text import. `NLTagger`
//  directly rather than `NSLinguisticTagger`: the `.lemma` scheme can return nil
//  tags, which the String convenience wrapper of `enumerateLinguisticTags`
//  force-unwraps into a trap.
//
//  `NLTagger` returns no `.lemma` tag while a language's assets are missing, so
//  callers see surface forms. `lemmas(in:language:)` asks `availableTagSchemes`
//  and requests missing assets once per language — a real device can pull them
//  down; a stock simulator cannot (the request times out after ~5 minutes with
//  NLNaturalLanguageErrorDomain Code=7, verified on iOS 26.5 — docs/
//  TASK-NL-lemmatizer.md). The user-facing first-run prompt is Issue #62's;
//  this is the mechanism half.
//

import Foundation
import NaturalLanguage

enum Lemmatizer {

    /// Lemmas for the word tokens of `text` that have one, in order, each paired
    /// with its range in `text`. A token with no lemma is simply absent — callers
    /// substitute the surface form.
    ///
    /// `language` pins the tagger (the answer judge knows the exercise's
    /// language); `nil` lets it identify the text itself (shared-text import).
    /// Either way the result is empty until the language's lemma assets are
    /// available, and the probe asks for them once per language per launch.
    static func lemmas(in text: String, language: NLLanguage? = nil)
        -> [(token: Range<String.Index>, lemma: String)] {

        // `.language` is registered so `dominantLanguage` can answer for the
        // nil-language (shared-text import) path — it is a tagAtIndex
        // convenience for NLTagSchemeLanguage and returns nothing without it.
        let tagger = NLTagger(tagSchemes: [.language, .lemma])
        tagger.string = text
        if let language {
            tagger.setLanguage(language, range: text.startIndex..<text.endIndex)
        }

        // The language the asset probe speaks for: the caller's when known,
        // else the tagger's own identification of the text.
        let probeLanguage = language ?? tagger.dominantLanguage
        guard let probeLanguage, probeLanguage != .undetermined,
              lemmaSchemeAvailable(for: probeLanguage) else { return [] }

        var lemmas = [(token: Range<String.Index>, lemma: String)]()
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word,
                             scheme: .lemma,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, tokenRange in
            if let tag { lemmas.append((token: tokenRange, lemma: tag.rawValue)) }
            return true
        }
        return lemmas
    }

    /// Whether `.lemma` can tag `language` right now; on a miss, asks for the
    /// assets once — surface forms stand until they land.
    private static func lemmaSchemeAvailable(for language: NLLanguage) -> Bool {
        if NLTagger.availableTagSchemes(for: .word, language: language).contains(.lemma) {
            return true
        }
        requestLemmaAssetsOnce(for: language)
        return false
    }

    /// Languages already asked for lemma assets this launch. The request is
    /// fire-and-forget and can take minutes to time out where assets cannot be
    /// had, so it must not be repeated per call.
    private static let requestLock = NSLock()
    private static var requestedLanguages = Set<NLLanguage>()

    private static func requestLemmaAssetsOnce(for language: NLLanguage) {
        requestLock.lock()
        let isNew = requestedLanguages.insert(language).inserted
        requestLock.unlock()
        guard isNew else { return }
        NLTagger.requestAssets(for: language, tagScheme: .lemma) { result, error in
            if result != .available {
                debugLog("lemma assets for \(language.rawValue): \(result), \(String(describing: error))")
            }
        }
    }
}
