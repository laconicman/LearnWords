# TASK — the lexical-class filter: the last NSLinguisticTagger vocabulary in match3

Written 2026-12-13, as the follow-up to [TASK-NL-lemmatizer](TASK-NL-lemmatizer.md)
(PR #64). That task unified lemmatisation on `NLTagger` but deliberately left
`match3`'s lexical-class filter on the deprecated `NSLinguisticTagger` vocabulary —
"lexical-class filtering untouched → verdicts unchanged" was the constraint, and this
doc scopes its migration. Read [ProgressModel](ProgressModel.md) § *The near-miss
judge (R5)* for where `match3` sits and how judge vintages are recorded.
`docs/` is authoritative; when it disagrees with a code comment, `docs/` wins.

## What the audit found

A sweep of the project for linguistic/language API symbols (2026-12-13, against the
iPhoneSimulator27.2 SDK headers and Apple's documentation) leaves exactly one live
consumer of the deprecated surface:

`filterLexicalClasses` inside `match3` — [General.swift](../LearnWords/Shared/General.swift)
lines 168–200 — calls:

| Symbol | Status |
|--------|--------|
| `NSLinguisticTagScheme.nameTypeOrLexicalClass` | **Deprecated** — Apple docs carry the "All NSLinguisticTagger API should be replaced with NaturalLanguage.framework API" banner; the header marks it `API_DEPRECATED(…, API_TO_BE_DEPRECATED)`, a soft deprecation that emits **no compiler warning**, which is why the build stays clean |
| `phrase.enumerateLinguisticTags(in:scheme:orthography:invoking:)` | **Not deprecated** — a live `StringProtocol` API; but its signature still exposes `NSLinguisticTagger.Options` and `NSOrthography`, and the only reason it is called here is to obtain those scheme tags |
| `NSOrthography.defaultOrthography(forLanguage:)` | **Not deprecated** (iOS 11+) — it exists here only to feed `enumerateLinguisticTags` |
| `NLLanguage(rawValue:)` | Current NaturalLanguage API — fine as-is |

Also stale but harmless: the commented-out `taggerLexical` block at
[General.swift](../LearnWords/Shared/General.swift) lines 191–213 still shows the old
`NSLinguisticTagger` approach. It is not compiled; the migration deletes it rather
than leaving three generations of dead code in one function.

Everything else language-related in the app is current: `Lemmatizer` (`NLTagger`,
`.lemma`/`.language`, `availableTagSchemes`, `requestAssets`), `UITextChecker`
(spell-check completions), `SFSpeechRecognizer` (dictation), `AVSpeechSynthesizer`
(TTS), `Locale`/`Locale.Language`. No action needed on any of them.

## The migration is a scheme-for-scheme swap — verified facts

Unlike the lemmatiser consolidation, this one has a same-named successor:

1. **`NLTagger` supports `NLTagScheme.nameTypeOrLexicalClass`** — documented semantics
   identical to the deprecated constant ("follows `nameType` for names,
   `lexicalClass` for all other tokens"), iOS 12+/macOS 10.14+. Below every floor in
   the project, so no `#available` and no runtime branch.

2. **The tag vocabulary is byte-identical — verified, not assumed.** A probe printing
   the `rawValue`s of both enums was compiled and run on the pinned iOS 26.5
   simulator (and natively on macOS), 2026-12-13: `NLTag.determiner` = `"Determiner"`
   = `NSLinguisticTag.determiner`, and likewise `particle`, `noun`, `otherWord`,
   `other`, `personalName`. The scheme raw value `"NameTypeOrLexicalClass"` matches
   too. The filter's `classes.contains(tag)` comparison ports unchanged — against
   `tag.rawValue`, or more cleanly against `[NLTag]` members.

3. **`NLTagger.enumerateTags(in:unit:scheme:options:)` yields `(NLTag?, Range<String.Index>)`**
   — the tag is optional where `enumerateLinguisticTags` force-unwraps. `Lemmatizer`
   already consumes this shape; a nil tag is the asset-starvation signal, not an error.

4. **Language/orthography hints carry over.** `NLTagger` has both
   `setLanguage(_:range:)` (what `Lemmatizer` uses) and `setOrthography(_:range:)` —
   the `NSOrthography` value can be passed through 1:1 if script fidelity is wanted;
   `setLanguage(NLLanguage(rawValue: lang))` is the simpler precedent-consistent
   choice. `NSOrthography` itself stays — it is not deprecated.

5. **Asset gating is the same story as `.lemma`.** On the pinned simulator,
   `availableTagSchemes(for: .word)` lists only `[Language, Script, TokenType]` —
   `.nameTypeOrLexicalClass` (and `.lexicalClass`) are absent, so `NLTagger` returns
   nil tags there. `requestAssets(for:tagScheme:)` is per-scheme, so the probe must
   ask for this scheme explicitly (see open questions).

## Behaviour preservation — the part that must be argued, not assumed

* **Degraded mode (no assets): identical pass-through, if nil maps to keep.** Today,
  asset-starved `NSLinguisticTagger` returns `Other` for every token; `Other` is not
  in the exclusion list, so every token is kept. With `NLTagger`, a nil tag must be
  treated the same way — keep the token. That is also why `determinersAreStillIgnored`
  stays red on the simulator either way: it fails today because `the` is *not*
  excluded, and it will keep failing until assets exist. Verified reasoning, not a
  guess — the failure mechanism is documented in TASK-NL-lemmatizer § Step 1.

* **Exclusion list unchanged.** `classes` stays `["Determiner", "Particle"]`.
  `nameTypeOrLexicalClass` returns name types (`PersonalName`, `PlaceName`,
  `OrganizationName`) for name tokens; those were never excluded and stay kept.

* **Token stream unchanged.** The current call passes no `options:` (default `[]`).
  `NLTagger.Options` has the same omit cases plus `joinContractions`; passing `[]`
  reproduces the token set. Do **not** copy `Lemmatizer`'s
  `[.omitWhitespace, .omitPunctuation]` — the class filter must see what the old API
  produced; downstream code already strips punctuation/whitespace itself
  ([General.swift](../LearnWords/Shared/General.swift) lines 228–232).

* **Tag *decisions* are reasoned, not verified.** The vocabulary is proven identical;
  whether `NLTagger`'s models return the same class as `NSLinguisticTagger`'s for
  every token is not — they are different frameworks and possibly different model
  vintages. For the two excluded classes on common words (`the` → Determiner,
  particles → Particle) agreement is near-certain; edge cases are exactly what
  `Match3Tests` exists to catch. If any verdict drifts, that is a semantic change and
  the judge vintage bumps per ProgressModel's rule — the log must be able to tell
  which matching ran.

* **Judge version.** No verdict change → keep the current `match3` vintage. Any
  drift → record the new one. (`judgeID` is a nullable `ReviewEvent` attribute;
  recording is not yet wired in live code — this is forward-looking guidance, same
  as the lemmatiser task left it.)

## Design

Recommended shape, mirroring the landed `Lemmatizer`:

* A sibling type in `Shared/` — `LexicalClassifier` reads right — wrapping
  `NLTagger(tagSchemes: [.language, .nameTypeOrLexicalClass])`, **fresh tagger per
  call** (match3 runs off-main on the speech path — the same thread-safety argument
  as `Lemmatizer`), `setLanguage` when the exercise language is known.
* `availableTagSchemes(for: .word, language:)` probe for `.nameTypeOrLexicalClass`,
  `requestAssets` once per language per launch behind the same NSLock pattern —
  until assets land, return "keep everything" (empty classification), matching the
  degraded pass-through above.
* Return `[(token: Range<String.Index>, tag: NLTag?)]` for `.word` units; the
  caller applies the exclusion list. Keeping the tag optional preserves the
  nil-means-keep policy at the boundary.
* `filterLexicalClasses` keeps its signature and its lemma lookup through
  `Lemmatizer`; only the class enumeration swaps over. The dead `taggerLexical`
  comment block goes.

Alternative considered and rejected: folding the scheme into `Lemmatizer` as a
second entry point. The asset probes are per-scheme, the return contracts differ
(ordered lemma pairs vs per-token classes), and `Lemmatizer`'s header comment is
lemma-specific — one wrapper per concern, same as the codebase already does.

Also considered: `.lexicalClass` instead of `.nameTypeOrLexicalClass`. For *this*
filter the outcome is equivalent (name-type tags were never excluded), but
`nameTypeOrLexicalClass` is the literal successor of the scheme being replaced —
take the faithful swap.

## Plan

1. **Implement `LexicalClassifier`** in `Shared/` per the design above; route
   `filterLexicalClasses` through it; delete the dead comment block. No change to
   the exclusion list, the lemma lookup, or `match3`'s downstream join/split logic.

2. **Build + full suite** on the pinned simulator
   (`id=651B025B-EF1E-4A7F-AE46-01A3C9F75FBD`, documented `xcodebuild` command,
   fresh `-resultBundlePath`, inspect the `.xcresult`). Expected: the same four
   environmental `Match3Tests` failures as the `main` baseline, nothing new —
   `determinersAreStillIgnored` cannot go green on a stock simulator.

3. **Device check** ([DeviceTestPlan](DeviceTestPlan.md)): `determinersAreStillIgnored`
   is the canary — green on hardware means `NLTagger` tags `the` as `Determiner`
   where `NSLinguisticTagger` did. This is the only verification that covers
   asset-ful tagging; the simulator cannot.

4. **Judge vintage**: keep the current `match3` ID if steps 2–3 show no verdict
   drift; bump and record it here if they do.

### Results — implemented and verified 2026-12-13

`LexicalClassifier` landed in `Shared/` exactly per the design above:
`NLTagger(tagSchemes: [.language, .nameTypeOrLexicalClass])`, fresh per call,
`setLanguage`, `.word` units, `options: []`, nil-tag-means-keep at the
`filterLexicalClasses` boundary, once-per-language `requestAssets` behind the
same NSLock pattern as `Lemmatizer`. The dead `taggerLexical` comment blocks are
gone; `filterLexicalClasses` keeps its signature and its lemma lookup.

* **Step 2, simulator — verified.** Full suite on the pinned iOS 26.5
  simulator: 503 argument-level passes, the same four environmental
  `Match3Tests` failures as the `main` baseline (`determinersAreStillIgnored`,
  `anIrregularPluralMatchesItsLemma`, `anIrregularVerbFormMatchesItsLemma`,
  `russianInflectionMatchesItsLemma`), nothing new. The degraded pass-through
  behaves exactly as designed: asset-missing languages keep every token.

* **Step 3, device canary — verified on iOS 18.** All seven `Match3Tests` pass
  on Tatyana's iPhone XR (iOS 18.7.12, USB) with the new code — including
  `determinersAreStillIgnored`, so `NLTagger` produces `Determiner` for `the`
  on asset-ful hardware. (Run needed two command-line accommodations recorded
  below.)

* **Tag agreement — verified on iOS 18, pending iOS 27.** A temporary probe
  suite (`DeviceProbeTests`, not committed) ran both engines side by side on
  Tatyana over 20 phrases (en×12, ru×4, es×2, de×2). `NLTagger` +
  `setLanguage` + `.nameTypeOrLexicalClass` produced **token-for-token
  identical** tags to `enumerateLinguisticTags` — same token stream (including
  whitespace/punctuation tokens), same classes, same quirky decisions
  (`пошла`→`PersonalName`, `Иваном`→`Determiner`, `don't`→`do`+`n't`), and
  identical verdict sets on every phrase. The `setOrthography` variant was
  also probed and **disqualified**: it degraded Russian to `Other` — `setLanguage`
  is the right hint, as designed. es/de on that device have no assets at all;
  both engines returned `Other` for every token and agreed in degradation.
  Note the degraded signal observed there was the `Other` *string*, not a nil
  tag — the keep-policy covers both since only `Determiner`/`Particle` are
  excluded.

* **Asset snapshot (iOS 18 device).** `availableTagSchemes` listed the full
  set (Lemma, LexicalClass, NameType, NameTypeOrLexicalClass) for **en and ru
  only**; `zh-Hans` had `LexicalClass` alone; every other probed language —
  including es/de/fr — had just Language/Script/TokenType. Most languages on a
  real device will run degraded until assets download, which is the same
  surface-form story `Lemmatizer` already handles and the same gap Issue #62's
  prompt addresses.

* **`requestAssets` could not be verified end-to-end.** All six probe requests
  on Tatyana (three `.nameTypeOrLexicalClass`→watch `.lemma`, three
  `.lemma`→watch `.nameTypeOrLexicalClass`) sat at `completion=pending` past
  ~122 s each with the `MA-auto{_failedLockContent}` /
  `MobileAssetError.AutoAsset:6503` errors in the device log — the device could
  not reach the asset service at all (USB-only, no usable network path). So the
  bundle-sharing question stays open; it is also moot for correctness — the
  classifier requests `.nameTypeOrLexicalClass` explicitly either way, once per
  language per launch. PavP (iOS 27.2.1, WiFi) was provisioned for the same
  probe but its install never completed — the device appears to have been
  locked for the duration; rerun `DeviceProbeTests` there if a second-OS
  agreement check or a completed asset request is wanted.

* **Judge vintage — keep the current ID.** No verdict drift was observed on
  simulator or on iOS 18 hardware; per the rule above, the `match3` vintage is
  unchanged. (`judgeID` recording is still not wired in live code — same
  forward-looking note as the lemmatiser task left.)

#### Running the suite on a physical device (what it took)

* The test target's `IPHONEOS_DEPLOYMENT_TARGET` is 26.5, above Tatyana's
  iOS 18 — the documented suite command refuses the device. The override
  `IPHONEOS_DEPLOYMENT_TARGET=18.0` on the `xcodebuild` command line builds the
  whole scheme at 18 and the tests run (test sources compile fine at 18).
* Tatyana's UDID was not in the team profiles; adding
  `-allowProvisioningUpdates -allowProvisioningDeviceRegistration` let
  `xcodebuild` register it and re-issue the profiles — no project changes.
* Swift Testing `print` output does not surface in the `.xcresult` APIs used
  here; the probe wrote its report to the app container's Documents instead,
  pulled back with
  `xcrun devicectl device copy from --device <udid> --domain-type appDataContainer --domain-identifier club.laconic.LearnWords --source Documents/<file> --destination <local>`.

## What this task is not

* Not a change to *what* `match3` filters — same exclusion list, same verdicts
  intended. It is a change to *which framework* produces the tags.
* Not the Issue #62 prompt — that owns the user-facing first-run nudge; the asset
  probe here is the mechanism half, same division as the lemmatiser.
* Not a `NSOrthography` removal — it is not deprecated and may still feed
  `setOrthography`.
* Not a reason to touch `UITextChecker`, `SFSpeechRecognizer`, or `AVSpeechSynthesizer`
  — all current.

## Open questions for the owner

* ~~Does `requestAssets(for: .nameTypeOrLexicalClass)` pull the same per-language
  asset bundle `.lemma` needs, or a separate one?~~ **Still open, and moot for
  correctness** — see *Results* above: no request completed on Tatyana (the
  device could not reach the asset service), and the classifier requests this
  scheme explicitly regardless. If a device with working asset delivery ever
  shows the schemes arriving together, the separate request is redundant but
  harmless.
* ~~Do `NLTagger` and `NSLinguisticTagger` agree on every token's class on
  asset-ful devices?~~ **Answered for the implemented path on iOS 18** —
  token-for-token identical across the probe corpus (see *Results*). iOS 27
  confirmation pending a PavP run; the `setOrthography` alternative is ruled
  out by the same data.
* ~~Should `LexicalClassifier` and `Lemmatizer` share one `NLTagger` instance
  per call?~~ **Resolved: separate types**, as recommended — the implementation
  matched the design and needed no sharing.
