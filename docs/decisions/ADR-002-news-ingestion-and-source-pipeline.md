# ADR-002: News Ingestion & Configurable Source Pipeline

## Status
Accepted

## Context
Every PSE trading day at 6:00 PM PHT (and on manual re-scan), PSEi Portfolio Advisor must evaluate the last 7 days of English and Tagalog news and corporate disclosures across the 30 PSEi stocks plus any manually tracked non-PSEi or dropped-PSEi holdings. The fetched items feed Gemini free tier (`ADR-009`) to classify each stock as `CLEAR` (required for `BUY`) or `MATERIAL_NEGATIVE` (triggers `SELL` on held positions) against 6 fixed catalysts, while citing exact URLs and publication dates for 100% of news claims.

A feasibility check across Philippine business news sources shows:
- **Direct publisher RSS:** BusinessWorld (`bworldonline.com/feed/`), Inquirer Business (`business.inquirer.net/feed`), and Philstar Business (`philstar.com/rss/business`) publish active RSS feeds, whereas Manila Bulletin (`mb.com.ph/feed/`) frequently returns HTTP 403 to automated fetchers (though `mb.com.ph` articles remain reachable via Google News RSS `site:mb.com.ph`). Direct RSS feeds also expose only the latest slice of articles, so a rolling 7-day cache is required to prevent items from aging off before 7 days.
- **Google News RSS:** Free and API-keyless, supports `when:7d`, `gl=PH`, English (`hl=en-PH`) and Tagalog (`hl=tl`), and `site:` filters, but since mid-2024 article URLs (`news.google.com/rss/articles/CBMi...`) require throttled `batchexecute` decoding (e.g., `googlenewsdecoder`) to recover canonical publisher URLs.
- **PSE Edge disclosures:** Already accessed via `ADR-001` (`edge.pse.com.ph/announcements/search.ax`, `openDiscViewer.do`, and `downloadHtml.do`), providing authoritative company-linked (`cmpy_id`) disclosures with zero ticker ambiguity.
- **Commercial news APIs:** Paid plans far exceed the total ≤ PHP 500/month budget (GNews Essential ~\$54/mo without Tagalog; NewsData.io Basic \$199.99/mo; NewsAPI \$449/mo), while free tiers impose 12–24 hour delays (missing same-day catalysts before 6:00 PM PHT) and short lookbacks or non-production terms.

## Constraining requirements
From `docs/brief.md` (and aligned with proposed `ADR-001`):
- **Configurable 6-source default:** Configurable source list defaulting to BusinessWorld, Inquirer Business, Philstar Business, Manila Bulletin Business, PSE Edge disclosures, and Google News RSS, covering PSEi 30 plus any manually entered non-PSEi/dropped-PSEi holdings (line 11).
- **Window & languages:** Rolling last 7 days of news/disclosures in English and Tagalog (line 11).
- **Grounded LLM input & citations:** Must supply fetched headlines/snippets plus exact URLs and publication dates so Gemini sees only fetched text and cites exact URLs/dates for 100% of claims feeding `News = CLEAR` (`BUY` gate) and `News = MATERIAL_NEGATIVE` (`SELL` trigger) (lines 14–15, 17, 19, 32).
- **Schedule & outage handling:** Runs at 6:00 PM PHT on PSE trading days (Cloud Scheduler) and via the manual re-scan button; news outages must mark news `UNVERIFIED` and block `BUY` while keeping holdings visible with warnings (line 12).
- **Budget, stack & compliance:** ≤ PHP 500/month combined budget with hard caps; solo Python on GCP Cloud Run / Firestore; personal non-redistributed use only; zero daily copy-pasting (lines 29, 35–37). Reuses `ADR-001`'s lightweight `httpx` client and PSE Edge `cmpy_id` directory.

## My preferences
- **Outage strictness (`UNVERIFIED`):** Tiered / quorum — mark `UNVERIFIED` (blocking `BUY`) if **PSE Edge** fails OR fewer than a minimum quorum of non-PSE news sources succeed; show a warning banner if a single secondary publisher is down.
- **Content depth:** Headlines + RSS snippets + **best-effort article lead/summary fetch** (first few paragraphs when accessible, falling back cleanly to the RSS snippet if blocked/paywalled), plus PSE Edge disclosure titles/HTML summaries.
- **Source config management:** **In-app Settings UI backed by Firestore**, seeded with the 6 default sources, allowing add/remove/toggle and alias edits without redeploying.
- **Carried over from `ADR-001`:** PHP 0/month preferred within ≤ PHP 500/month total cap; lightweight HTTP/Python on Cloud Run; pragmatic personal-use ToS; no prior vendor lock-in.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Hybrid Direct RSS + Google News RSS (`en-PH` & `tl`) + PSE Edge Disclosures** | Best fit: covers all 6 default sources (direct RSS + automatic `site:` Google News fallback for `mb.com.ph` if 403'd), 7-day rolling EN + TL coverage, same-day news, exact canonical citations, and genuine multi-source quorum resilience. | Low initially; standard Python (`httpx`, `feedparser`, `BeautifulSoup`/readability, `googlenewsdecoder`). | PHP 0/mo. | Medium: 3 small adapters (`pse_edge`, `rss`, `google_news_rss`), rolling 7-day Firestore cache, curated ticker-alias matching, and throttled Google News URL decoding. | Very high: standard Python XML/HTML tooling with deterministic fixture tests. | Low: adapter registry backed by Firestore Settings; no single-vendor dependency. |
| **B. Google News RSS Aggregator-Only (`site:` filters) + PSE Edge Disclosures** | Good functional fit, weaker outage resilience: covers all 4 PH publishers and 7-day EN/TL queries with 2 adapters, but shares one upstream endpoint for all non-PSE news (weakening quorum protection) and doesn't natively support arbitrary custom RSS feeds. | Low initially; simplest 2-adapter codebase. | PHP 0/mo. | Low–Medium upfront, higher fragility if Google News RSS throttles Cloud Run IPs (HTTP 429) or changes `batchexecute` decoding. | Very high: minimal adapter surface area. | High (for news): all non-PSE news depends on Google News RSS's undocumented search/decoding endpoints. |
| **C. NewsData.io Free Tier (PH + Filipino) + PSE Edge + Direct RSS Supplement** | Partial fit: clean JSON, canonical URLs, and Filipino support, but 12-hour delay and 48-hour lookback on free tier miss same-day 6:00 PM PHT catalysts and require direct RSS + daily caching anyway. | Low initially; REST JSON + RSS + PSE Edge. | PHP 0/mo free tier (paid jump is \$199.99/mo, unusable). | Medium: adds API key/quota management on top of direct RSS and PSE Edge adapters. | High: documented JSON API plus standard RSS/PSE Edge adapters. | Medium: free-tier quotas/terms can tighten with no affordable upgrade path. |

## Decision
Adopt **Option A: Hybrid Direct RSS + Google News RSS (`en-PH` & `tl`) + PSE Edge Disclosures**, with a Firestore-backed configurable source & alias registry and rolling 7-day news cache:

1. **Three lightweight Python adapters behind a common `NewsSourceAdapter` interface:**
   - **`pse_edge` (Tier 1 — Mandatory):** Reuses `ADR-001`'s polite `httpx` client and `cmpy_id` directory to fetch the last 7 days of disclosures per tracked company (`announcements/search.ax`, `openDiscViewer.do?edge_no=...`, and clean HTML summaries from `downloadHtml.do?file_id=...`), mapping directly by `cmpy_id` with zero ticker ambiguity.
   - **`rss` (Tier 2 — Direct Publisher Feeds):** Fetches configured direct RSS/Atom feeds via `httpx` + `feedparser` (defaulting to BusinessWorld `https://www.bworldonline.com/feed/`, Inquirer Business `https://business.inquirer.net/feed`, Philstar Business `https://www.philstar.com/rss/business`, and Manila Bulletin Business if accessible), accumulating items into Firestore's rolling 7-day cache so busy feeds never drop recent articles before 7 days.
   - **`google_news_rss` (Tier 2 — Search & Fallback Aggregator):** Queries `https://news.google.com/rss/search` with `when:7d` and `gl=PH` across both English (`hl=en-PH&ceid=PH:en`) and Tagalog (`hl=tl&gl=PH&ceid=PH:tl`) using batched company/alias queries for tracked stocks, and serves as an automatic `site:` domain fallback for configured publishers whose direct RSS feed blocks requests (e.g., `site:mb.com.ph`).
2. **Configurable source & ticker-alias store (Firestore + Settings UI):**
   - Seed Firestore on first run with the 6 default sources (each storing `id`, `name`, `adapter_type`, `tier`, `enabled`, `url`/`query_config`, `fallback_site_domain`, and `languages`) plus a curated per-stock `aliases` list (ticker, full corporate name, common shorthand/brand names, and case-sensitive/whole-word matching flags to avoid false positives on short tickers like `SM`, `AC`, `TEL`).
   - Expose an in-app **Settings UI** to add, remove, or toggle sources and edit stock aliases without redeploying.
3. **Deterministic matching, canonical URL resolution & deduplication:**
   - Match direct-RSS items against tracked stocks using whole-word/case-aware ticker and alias rules (while PSE Edge disclosures match directly by `cmpy_id`).
   - For matched Google News RSS items only (minimizing request volume), perform throttled canonical-URL decoding (e.g., `googlenewsdecoder`); if decoding hits HTTP 429 or fails, fall back safely to the Google News URL plus publisher title so the citation remains valid.
   - Deduplicate across sources using normalized canonical URL first, then normalized headline + date similarity, preserving all source attributions and exact publication timestamps.
4. **Best-effort article lead/summary fetch:**
   - For matched non-PSE news items with a resolved publisher URL, attempt a lightweight HTTP GET (strict timeout, polite headers) to extract the first 2–3 body paragraphs (e.g., via BeautifulSoup/readability); on HTTP 403, paywall, timeout, or Cloudflare challenge, fall back cleanly to the RSS headline + snippet without failing the scan.
5. **Tiered / quorum outage detection (`UNVERIFIED` policy):**
   - Record per-source fetch status (`ok`, `degraded_fallback`, `failed`, timestamp, error) on every scan.
   - Mark news **`UNVERIFIED`** (blocking `BUY`) if **Tier 1 (`pse_edge`) fails** OR if **fewer than the configured Tier-2 quorum** of enabled non-PSE sources succeed (default: `< 2` healthy Tier-2 sources, or both Google News RSS and a majority of direct RSS feeds fail).
   - If a single secondary publisher fails while quorum holds (e.g., `mb.com.ph` 403 or temporary timeout), keep scans operational and surface a clear **source warning banner** in the UI and daily email.

## Consequences
### Positive
- **PHP 0/month operating cost** with zero news API keys or paid subscriptions, preserving the ≤ PHP 500/month budget.
- **True multi-source outage resilience:** A single Cloudflare-protected publisher or temporary Google News RSS rate limit degrades gracefully to a warning rather than falsely halting all `BUY` evaluations, while PSE Edge outages or broad news failures reliably trigger `UNVERIFIED`.
- **Same-day English & Tagalog coverage** with canonical publisher/PSE Edge URLs and timestamps ready for `ADR-009`'s grounded Gemini citation checks.
- **Zero-redeploy extensibility:** New RSS feeds, publisher URL changes, or stock aliases can be adjusted directly in the in-app Settings UI.

### Negative / Trade-offs
- **Higher pipeline complexity than a single news API:** Requires maintaining 3 lightweight adapters, a rolling 7-day Firestore cache, cross-source deduplication, and curated alias rules for short/ambiguous PSE tickers.
- **Fragile Google News URL decoding & publisher lead fetching:** Google News `batchexecute` decoding and publisher article pages can rate-limit or block Cloud Run IPs, requiring careful throttling and graceful fallback to RSS snippets/Google News links.
- **Verification spike required:** Live RSS URLs (especially `mb.com.ph`), Cloud Run egress acceptance by Google News RSS / PH publishers, and Tagalog query recall must be verified early in implementation.

## Revisit when
- Cloud Run egress IPs are persistently rate-limited or blocked (HTTP 403/429) by Google News RSS and multiple PH publishers simultaneously, causing frequent false `UNVERIFIED` blocks.
- Google changes Google News RSS / `batchexecute` URL resolution in a way that breaks canonical URL decoding and degrades deduplication or citation quality.
- Deterministic ticker/alias matching produces excessive false positives (wasting Gemini free-tier quota) or misses material Tagalog/English news for held stocks.
- An affordable, low-latency commercial Philippine + Tagalog news API becomes available within the ≤ PHP 500/month budget ceiling.
