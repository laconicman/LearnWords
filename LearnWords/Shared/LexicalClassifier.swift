//
//  LexicalClassifier.swift
//  LearnWords
//
//  The answer judge's lexical-class tagger — a thin wrapper over `NLTagger`'s
//  `.nameTypeOrLexicalClass` scheme, replacing the deprecated
//  `NSLinguisticTagger` vocabulary `enumerateLinguisticTags` exposed. The tag
//  strings are identical across the two APIs (verified token-for-token on
//  device, 2026-12-13 — docs/TASK-NL-lexical-class.md).
//
//  `NLTagger` returns nil tags while a language's assets are missing; callers
//  treat nil as "keep the token", the same pass-through the asset-starved
//  `NSLinguisticTagger` produced with `Other`. `tags(in:language:)` asks
//  `availableTagSchemes` and requests missing assets once per language — a
//  real device can pull them down; a stock simulator cannot (the same asset
//  story as `.lemma`, docs/TASK-NL-lemmatizer.md).
//

import Foundation
import NaturalLanguage

enum LexicalClassifier {

    /// `nameTypeOrLexicalClass` tags for every token of `text`, in order, each
    /// paired with its range in `text`. The tag is nil while the language's
    /// assets are missing. Whitespace and punctuation are enumerated, not
    /// omitted (unlike `Lemmatizer.lemmas`): `match3` joins the kept surface
    /// forms and re-splits them on caller-supplied delimiters — space among
    /// them on the spoken path — so dropping those tokens would merge words.
    ///
    /// `language` pins the tagger (the answer judge knows the exercise's
    /// language). The asset probe asks for `.nameTypeOrLexicalClass` once per
    /// language per launch.
    static func tags(in text: String, language: NLLanguage)
        -> [(token: Range<String.Index>, tag: NLTag?)] {

        // A fresh tagger per call: match3 runs off-main on the speech path —
        // the same thread-safety argument as Lemmatizer.
        let tagger = NLTagger(tagSchemes: [.language, .nameTypeOrLexicalClass])
        tagger.string = text
        tagger.setLanguage(language, range: text.startIndex..<text.endIndex)

        requestClassAssetsIfNeeded(for: language)

        var tags = [(token: Range<String.Index>, tag: NLTag?)]()
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word,
                             scheme: .nameTypeOrLexicalClass, options: []) { tag, tokenRange in
            tags.append((token: tokenRange, tag: tag))
            return true
        }
        return tags
    }

    /// Whether `.nameTypeOrLexicalClass` can tag `language` right now; on a
    /// miss, asks for the assets once. The enumeration in `tags` runs either
    /// way — nil tags are the degraded signal callers already handle.
    private static func requestClassAssetsIfNeeded(for language: NLLanguage) {
        guard !NLTagger.availableTagSchemes(for: .word, language: language)
            .contains(.nameTypeOrLexicalClass) else { return }
        requestClassAssetsOnce(for: language)
    }

    /// Languages already asked for lexical-class assets this launch — the same
    /// once-per-language rule as Lemmatizer's lemma probe, since the request
    /// is fire-and-forget and can take minutes to time out where assets
    /// cannot be had.
    private static let requestLock = NSLock()
    private static var requestedLanguages = Set<NLLanguage>()

    private static func requestClassAssetsOnce(for language: NLLanguage) {
        requestLock.lock()
        let isNew = requestedLanguages.insert(language).inserted
        requestLock.unlock()
        guard isNew else { return }
        NLTagger.requestAssets(for: language, tagScheme: .nameTypeOrLexicalClass) { result, error in
            if result != .available {
                debugLog("lexical-class assets for \(language.rawValue): \(result), \(String(describing: error))")
            }
        }
    }
}
