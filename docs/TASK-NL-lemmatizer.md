# TASK — the lemmatiser: one NLTagger path, no OS split

Written 2026-12-13, prompted by the four `Match3Tests` lemma cases that fail on the
iOS 26.5 simulator during the PR #61 run (flagged in that PR's body). Read
[Roadmap](Roadmap.md) for priority, [TechDebt](TechDebt.md) for the register,
[ProgressModel](ProgressModel.md) § *The near-miss judge (R5)* for where lemmatisation
sits in the judging ladder, and
[Issue #62](https://github.com/laconicman/LearnWords/issues/62) for the language-assets
prompt this touches but does not own. `docs/` is authoritative; when it disagrees with a
code comment, `docs/` wins.

## The premise, corrected

The request was to research what Apple superseded `NLTagger` with and to plan a runtime
split by OS version, mindful of a planned macOS slice. **The first half of that premise
is wrong, and the second half turns out not to be needed.** Both are worth stating plainly
before any code moves, because the wrong premise would have produced a split that buys
nothing.

### NLTagger is not obsolete

`NLTagger` is the *current* API, not a deprecated one. WWDC20 (session 10657, *Make apps
smarter with Natural Language*) deprecated **`NSLinguisticTagger`** and directed
developers to the NaturalLanguage framework — `NLTagger` is that framework's tagger.
Apple's own documentation still lists `NLTagger` and `NLTagScheme.lemma` as the way to
lemmatise, with no "use X instead" notice. The newer on-device AI surface — the
Foundation Models framework, Core AI, MLX — is a *different* capability (generative and
tool-using models, iOS 26+/macOS 26+), not a lemmatiser, and `ProgressModel` already
places it one rung above lemmatisation in the judging ladder. There is no NLTagger
successor to migrate to.

One real cleanup does fall out of this: the app currently lemmatises through **two**
different taggers. `match3` uses `NLTagger` ([General.swift](../LearnWords/Shared/General.swift)), while
`WordTableViewController.lemmas(from:)` still uses the **deprecated**
`NSLinguisticTagger` ([WordTableViewController.swift](../LearnWords/Features/Words/WordTableViewController.swift)). That
second site is the actual obsolescence in the tree — not `NLTagger`, but the older class
it replaced.

### There is no OS-version split for lemmatisation

The lemmatiser's availability, from Apple's documentation:

| API | iOS | macOS |
|-----|-----|-------|
| `NLTagScheme.lemma` | 12.0+ | 10.14+ |
| `NLTagger.availableTagSchemes(for:language:)` | 12.0+ | 10.14+ |
| `NLTagger.requestAssets(for:tagScheme:)` | 13.0+ | 10.15+ |

The app's iOS floor is **15.0** ([Design.md](Design.md) § *the floor is iOS 15*), and the
macOS slice will set its own floor at whatever modern macOS the slice targets — either
way both are far above every threshold above. So `NLTagger`, the lemma scheme, and both
asset APIs are available **everywhere the app runs, on both platforms, with no
`#available` and no runtime version branch.**

The only version-branched natural-language work in the project is the Foundation Models
judge (`ProgressModel` rung 4, iOS 26+/macOS 26+), and that is a *separate* feature with
its own `#available` gate — orthogonal to lemmatisation, already documented, and not
something this task should pull forward.

### What the macOS slice actually needs

Because the NaturalLanguage framework is the same API on iOS and macOS, the lemmatiser
is **one shared file with no per-OS branching** — the same conclusion `Design.md` reached
for the store and the scoring model. The only macOS-specific work is the usual
(`#if os(macOS)` imports, windowing) at the slice's own seams, not in the lemmatiser. So
the "runtime split by OS version, mindful of macOS" resolves to: *no split in the
lemmatiser; share it.*

## The real problem: assets, not versions

The simulator failures are not an OS-version problem and probably not an `NLTagger`
problem either — `NLTagger` returns no `.lemma` tag when the underlying language asset
isn't present, and `match3` then falls back to the surface form ([General.swift](../LearnWords/Shared/General.swift)),
so `mice` no longer matches `mouse`. Apple exposes exactly the two hooks for this:

* `NLTagger.availableTagSchemes(for:language:)` — is the lemma scheme usable for this
  language *right now*.
* `NLTagger.requestAssets(for:tagScheme:)` — ask the framework to pull the missing asset
  down (iOS 13+/macOS 10.15+, so within reach everywhere).

Whether the lemma asset is genuinely gated this way, and whether `requestAssets` fixes
the simulator cases, is **unverified** — it is the first task below, and it is the same
investigation [Issue #62](https://github.com/laconicman/LearnWords/issues/62) opens for
the broader language-assets prompt. The two should be sequenced together: confirm the
mechanism once, then both the lemmatiser fallback and the first-run prompt read the same
answer.

## Plan

Small, and deliberately so — this is a consolidation plus an asset probe, not a new
subsystem.

1. **Confirm the mechanism (investigation, no code).** On the failing simulator, call
   `NLTagger.availableTagSchemes(for: .word, language:)` for `en` and `ru` and check
   whether `.lemma` is listed; then `requestAssets(for: .lemma)` and re-run
   `Match3Tests`. Record the result in this file. If the asset request does not restore
   lemmas on the simulator, the fallback behaviour (surface form) is the correct
   degradation and the issue is simulator-only asset provisioning, not app code.

2. **One lemmatiser, two callers.** Extract a single `Lemmatizer` (a thin wrapper over
   `NLTagger(tagSchemes: [.lemma])`) in `Shared/` or `Model/`, and route both
   `match3`'s `filterLexicalClasses` and `WordTableViewController.lemmas(from:)` through
   it. Migrate `lemmas(from:)` off `NSLinguisticTagger` in the same change — that is the
   deprecation cleanup, and it removes the second, divergent lemmatisation path. No
   behaviour change to `match3`'s verdicts; the judge version string stays `match3/v1`
   because the matching semantics are unchanged (only the tagger underneath is unified).

3. **Asset probe at the point of use.** Before relying on lemmas for a language, check
   `availableTagSchemes` and, if `.lemma` is missing, `requestAssets` once and fall back
   to surface forms until it lands. This is the lemmatiser's half of Issue #62 — the
   first-run *prompt* is #62's, the *mechanism* is this task's. Keep them separate so
   #62 can ship the prompt without waiting on this, and this can ship the probe without
   the prompt.

4. **macOS readiness note, no code.** When the macOS slice starts, the `Lemmatizer` from
   step 2 is already cross-platform; the slice only needs to confirm the deployment
   target clears macOS 10.15 (it will) so `requestAssets` is available. Record that here
   so the slice doesn't re-derive it.

## What this task is not

* Not a move to Foundation Models / Core AI / MLX for lemmatisation — those don't
  lemmatise, and the FM judge is a separate, later rung.
* Not an OS-version split — there is none to make; both platforms clear every threshold.
* Not the Issue #62 prompt — that owns the user-facing first-run nudge; this owns the
  lemmatiser's own asset handling.

## Open questions for the owner

* Does `requestAssets(for: .lemma)` actually restore lemmas on a stock simulator, or is
  the simulator's asset set fixed at build time? Step 1 answers this; if the latter, the
  lemmatiser probe still matters for real devices and the simulator cases stay red until
  CI provisions assets.
* Should `lemmas(from:)` (shared-text import) and `match3` (answer judging) share one
  `Lemmatizer` type, or stay as two thin callers over a shared `NLTagger` helper? Leaning
  to the former for one source of truth, but the import path only ever needs the *first*
  lemma, which a shared type can still serve.
