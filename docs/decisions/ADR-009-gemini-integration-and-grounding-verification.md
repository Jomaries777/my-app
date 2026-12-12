# ADR-009: Gemini Integration, Structured Output & Citation-Grounding Verification

## Status
Accepted

## Context
During every trading-day scan (and manual re-scan), PSEi Portfolio Advisor evaluates the rolling 7-day English and Tagalog news and PSE Edge disclosures fetched by `ADR-002` across all 30 PSEi stocks plus any manually tracked non-PSEi or dropped-PSEi holdings. The Gemini free tier (Google AI Studio) strictly summarizes fetched headlines/snippets/leads and classifies each stock as **`CLEAR`** (required for `BUY`) or **`MATERIAL_NEGATIVE`** (triggers `SELL` on held positions) against 6 fixed catalysts — while citing exact URLs and publication dates for 100% of claims and never inventing or altering numbers.

Two late-2026 Gemini API realities heavily constrain this integration:
- **Official Python SDK:** `google-genai` is the sole supported official SDK (`google-generativeai` was deprecated in November 2025) and supports full JSON Schema enforcement (`response_mime_type="application/json"` + `response_json_schema=Model.model_json_schema()`) validated via Pydantic v2.
- **Tight, dynamic free-tier quotas:** In 2026, Google manages free-tier quotas dynamically per AI Studio project (e.g., ~5 RPM / ~20 RPD on free Flash tiers vs. ~15 RPM / ~500 RPD on Flash-Lite tiers, alongside periodic model deprecations). Sending 30+ uncached single-stock calls per scan risks exhausting daily limits (`429 RESOURCE_EXHAUSTED`) and causing frequent `UNVERIFIED` blocks, whereas skipping 0-article stocks, caching unchanged article sets, and micro-batching changed stocks reduces a full scan to ~0–6 API calls.

## Constraining requirements
From `docs/brief.md`, `pyproject.toml`, and proposed `ADR-002`, `ADR-007`, `ADR-008`:
- **Fixed tier & budget isolation:** Must use Gemini free tier via Google AI Studio inside a separate billing-disabled AI Studio project (`ADR-007`), with configurable model IDs, respecting app call ceilings (default ≤ 60 calls/day), and marking news `UNVERIFIED` / blocking `BUY` on quota exhaustion (`docs/brief.md` lines 12, 17, 35; `ADR-007`).
- **6 fixed catalysts & bilingual input:** Must evaluate English and Tagalog 7-day news/disclosures (`ADR-002`) strictly into `CLEAR` vs. `MATERIAL_NEGATIVE` against the 6 fixed catalysts: (1) profit warning/miss/guidance cut; (2) dividend cut/suspension; (3) SEC/PSE sanction, suspension, or material litigation; (4) restatement/qualified audit/governance fraud; (5) credit downgrade/default; (6) major operational/franchise loss (`docs/brief.md` lines 14–15, 17).
- **Strict grounding & prompt-drift protection:** Gemini sees only fetched headlines/snippets/leads + precomputed numbers (no live web search), cites exact URLs/dates per claim (100% verifiability), cannot invent/alter numbers, and must guard against LLM prompt drift (`docs/brief.md` lines 17, 19, 32, 41).
- **Runtime & typing fit:** Must finish cleanly inside `ADR-008`'s `600s` scan budget and work with Python 3.13, `mypy --strict`, and zero-network `pytest` unit tests (`pyproject.toml`).

## My preferences
- **Single-stock verification failure:** **Per-stock `UNVERIFIED` (isolated fail-closed)** — if 1 stock fails JSON/citation/number verification after 1 retry, mark *that stock* `UNVERIFIED` (blocking `BUY` on that stock and showing raw fetched headlines + warning if held) without failing the other verified stocks.
- **Caching & quota conservation:** **Content-hash cache by default + optional "Force refresh news AI" checkbox** — skip Gemini for 0-article stocks (deterministic `CLEAR` when Tier-1/Tier-2 news quorum passed) and reuse verified results when a stock's exact fetched article set + prompt version + model is unchanged.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Official `google-genai` SDK + Micro-Batched Calls (5–8 stocks/call) + `article_id`-Indexed Pydantic Schema + Deterministic Python Verifier** | Best fit: reduces a fresh 30-stock scan to ~2–6 calls (surviving tight ~5 RPM / ~20 RPD free limits), makes URL/date hallucination impossible via `article_id` hydration, deterministically checks numeric grounding, and isolates errors via single-stock retry → per-stock `UNVERIFIED`. | None yet; small, explicit `google-genai` + Pydantic v2 module behind a `NewsClassifier` protocol. | PHP 0/mo (billing-disabled AI Studio free tier). | Low: configurable primary + fallback free-tier model IDs in env/Settings adapt to model deprecations without code changes. | Very high: first-party `google-genai` + Pydantic v2 + `mypy --strict`; easy to fake `NewsClassifier` and unit-test English + Tagalog fixtures in `pytest`. | Low: thin ~60-line adapter touches `google-genai`; schemas, prompts, caching, and verifier are pure Python. |
| **B. Official `google-genai` SDK + 1-Stock-Per-Call (Sequential Throttled) + `article_id`-Indexed Schema + Deterministic Verifier** | Good accuracy, fragile quota fit: avoids multi-stock prompt framing, but burns 15–30+ API calls on a fresh scan — rapidly hitting ~20 RPD free Flash caps and spending 1–3+ min sleeping on RPM throttles. | None yet; slightly simpler loop than Option A. | PHP 0/mo (higher risk of frequent daily `429` → `UNVERIFIED` blocks). | Low–Medium: more frequent quota exhaustion and backoff delays if free RPD tightens. | Very high: simple 1-to-1 loop. | Low: same thin adapter around `google-genai`. |
| **C. Multi-LLM Framework (`LangChain` / `LiteLLM` / `Instructor`) + Micro-Batched Calls** | Over-engineered for 1 fixed provider: adds heavy transitive dependencies, larger Docker image (`ADR-003`), breaking version churn, and weaker `mypy --strict` support than a native `google-genai` adapter behind our own Python `Protocol`. | None yet; extra framework concepts to learn. | PHP 0/mo. | Medium: extra dependency churn and debugging layers over `google-genai`. | Medium–High: AI agents often mix stale framework versions/APIs. | Low (for LLM swap), Medium (framework churn). |

## Decision
Adopt **Option A: Official `google-genai` SDK + Micro-Batched Calls (5–8 stocks/call) + `article_id`-Indexed Pydantic Schema + Deterministic Python Verifier + Content-Hash Cache**:

1. **SDK, model configuration & quota resilience:**
   - Use the official **`google-genai`** async/sync client wrapped behind a typed `NewsClassifier` protocol (`GeminiNewsClassifier` in prod; deterministic `FakeNewsClassifier` in `pytest`).
   - Connect strictly to `ADR-007`'s **billing-disabled Google AI Studio project** (`GEMINI_API_KEY`).
   - Configure **`GEMINI_PRIMARY_MODEL`** (defaulting to the current high-RPD free-tier model, e.g., `gemini-3.5-flash-lite`) and optional **`GEMINI_FALLBACK_MODEL`** (e.g., `gemini-3.8-flash` or `gemini-4-hydrogen`), editable via env/Settings without code changes.
   - Respect `ADR-007`'s daily/monthly call ceilings, apply paced RPM throttling + bounded exponential backoff on transient per-minute `429`s, fall back to the secondary free model if the primary returns `limit: 0` or daily `429`, and if quota remains exhausted mark all unverified stocks **`UNVERIFIED`** (blocking `BUY`).
   - Explicitly disable Google Search / external grounding tools so Gemini sees **only** the prompt's fetched text and precomputed numbers, and pin `temperature=0.0` with a versioned prompt constant (`PROMPT_VERSION`).
2. **Quota conservation (0-article short-circuit + content-hash caching):**
   - If `ADR-002`'s Tier-1/Tier-2 news outage check passed and a stock has **0** matched articles/disclosures in the past 7 days: skip Gemini and deterministically output `CLEAR` (`"No material news or PSE Edge disclosures in the last 7 days."`, citations `[]`).
   - For stocks with ≥ 1 article, compute `input_hash = sha256(PROMPT_VERSION, model, ticker, sorted_article_canonical_ids_and_content_hashes)`. Reuse the previously verified Firestore classification unless the user explicitly ticks **"Force refresh news AI"** on Manual Re-scan.
3. **Micro-batching & `article_id`-indexed Pydantic JSON Schema:**
   - Group uncached stocks into batches of **5–8 stocks per request** (also capped by input character/token budget so prompts stay concise and well inside TPM limits).
   - Assign each fetched article/disclosure within a stock a deterministic short ID (`"A1"`, `"A2"`, …) alongside its source, published date, headline, and snippet/lead, plus any precomputed numeric metrics.
   - Enforce strict JSON output via `response_mime_type="application/json"` and `response_json_schema=BatchNewsClassification.model_json_schema()`, validating via Pydantic v2:
     - Per stock: `ticker`, `classification: Literal["CLEAR", "MATERIAL_NEGATIVE"]`, `matched_catalysts: list[CatalystEnum]` (exact 6 fixed catalysts), `claims: list[GroundedClaim]` where each claim has `summary_text`, `catalyst` (optional), and `article_ids: list[str]`.
4. **Deterministic citation & numeric grounding verification (+ isolated retry):**
   - **Article-ID hydration (zero fabricated URLs/dates):** Verify every cited `article_id` exists in that stock's exact fetched input list, and hydrate canonical `url`, `published_date`, and `source` directly from Firestore (`ADR-002`). Never accept free-typed URLs or dates from the LLM.
   - **Catalyst/classification invariants:** Require `classification == "MATERIAL_NEGATIVE"` iff `len(matched_catalysts) >= 1` AND every matched catalyst has ≥ 1 claim citing a valid `article_id`.
   - **Numeric grounding check:** Extract numeric tokens (currency amounts, percentages, years, ratios, counts) from Gemini's claim/summary text and normalize common unit notations (`2.5B` ↔ `2.5 billion`, `1,200` ↔ `1200`, `PHP`/`₱`/`P`); reject any claim containing a number absent from both its cited input article(s) and the stock's precomputed input numbers.
   - **Isolated per-stock retry & fail-closed fallback:** If any stock in a batch fails schema, article-ID, catalyst, or numeric verification, retry **that single stock once** (with explicit error feedback). If the retry still fails, mark **only that stock** `UNVERIFIED` (blocking `BUY` and displaying its raw fetched headlines + warning if held) without failing the other verified stocks.
5. **Prompt-drift regression suite:**
   - Maintain versioned prompt templates and a `pytest` golden fixture suite (covering English and Tagalog samples of all 6 negative catalysts, benign/ambiguous noise, and adversarial hallucinated URLs/numbers) verifying the deterministic validator on every PR and providing an opt-in manual eval script against live Gemini whenever `PROMPT_VERSION` or the model changes.

## Consequences
### Positive
- **PHP 0/month and free-tier-resilient:** Skipping 0-article stocks, content-hash caching, and micro-batching keep most daily scans to ~0–6 Gemini calls, easily fitting within tight 2026 RPM/RPD limits and `ADR-008`'s `600s` window.
- **Mathematically grounded URL/date citations:** Citing deterministic `article_id`s and hydrating URLs/dates from Firestore guarantees 100% exact citations with zero hallucinated links.
- **Isolated fail-closed reliability:** One malformed stock response cannot block verified recommendations on the other 29 stocks, while still safely blocking `BUY` on any unverified ticker.
- **Low dependency footprint & strict typing:** Official `google-genai` + Pydantic v2 keeps the Docker image slim and `mypy --strict` / `pytest` clean.

### Negative / Trade-offs
- **Numeric-normalizer tuning:** Strict numeric verification across English and Tagalog business phrasing (e.g., `"2.5 bilyon"`, `"PHP 2.5B"`, rounding differences) requires careful unit-normalization rules and fixture coverage to avoid false `UNVERIFIED` rejections.
- **Batch orchestration complexity:** Splitting micro-batches and retrying individual failing stocks adds slightly more state-handling code than a naive 1-stock-per-call loop.
- **Free-tier data privacy & model churn:** Google AI Studio Free Tier prompts/outputs may be used by Google to improve products (acceptable here because prompts contain only public PH news headlines/disclosures and precomputed public metrics — **never** personal portfolio holdings, cash, or trade sizes!), and model IDs must be updated in config if Google retires a free-tier model.

## Revisit when
- Google lowers free-tier RPD/RPM limits further or removes Flash/Flash-Lite models from the AI Studio Free Tier such that even micro-batched scans routinely hit `429` → `UNVERIFIED`.
- Multi-stock micro-batching shows measurable cross-stock classification errors in prompt-drift evals (reduce batch size to 2–3 or 1 stock/call on a high-RPD Flash-Lite model).
- Numeric verification produces frequent false rejections on valid Tagalog/English summaries despite normalization tuning (tighten prompt instructions to quote numbers verbatim or add structured numeric-span quoting).
