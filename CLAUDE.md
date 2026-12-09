# DharmaMitra Agent Starterpack — Project Context

This folder is a starter project for using Claude Code with the **DharmaMitra**
and **DharmaNexus** APIs to do three things on classical Asian Buddhist texts (and to OCR scans of them first, see the OCR section):

1. **Translation** — multi-witness machine translation of canonical passages
   (Tibetan, Chinese, Pali, Sanskrit → English / German / …) with the user's
   own reference translations and glossaries threaded in as context.
2. **Philology / critical editions** — using cross-language parallel retrieval
   to surface variant readings, suggest emendations, and build a critical
   apparatus around a passage.
3. **Intertextuality research** — using DharmaNexus's precomputed match layer to
   map how a text relates to the rest of the canon: which works quote, share, or
   rework it, and where its passages travel across collections and languages.

A user typically arrives with: a source text in one or more canon languages,
optional reference translations of the same or related works, and a goal
(translate this whole sūtra; build an apparatus around chapter 5; trace what the
Abhidharmakośabhāṣya draws on; etc.).

Your job is to drive the DharmaMitra API on their behalf — chunking, threading
context, citing properly, and writing structured output to disk.

---

## The translation & search endpoints

Both POST, both JSON, both unauthenticated. Call via the wrapper scripts —
they're already on PATH-shape and handle timeouts:

- `./scripts/cat-translate.sh` → `POST /cat-translate/v1/translate` — multi-source synthesised translation
- `./scripts/primary-search.sh` → `POST /primary/` — canonical corpus search

Pipe the JSON body in on stdin, or pass `--file body.json`. Add `--trim` to
`primary-search.sh` to strip the heavy `vector` and `text_new` fields before
feeding results to a model.

The third capability, **intertextuality**, runs on the DharmaNexus `api-db`
endpoints via `./scripts/nexus.sh` (+ the local `identify-text.py`) — see the
dedicated section below.

### 1. cat-translate — multi-source canonical translation

Use when: the user has the same passage in two or more of the four canon
languages and wants one synthesised translation that weighs the witnesses
against each other. Works with one witness too, but single-source quick
translation has lighter-weight endpoints elsewhere — only use this one when
you actually want the multi-source synthesis or the per-language search-augmented
prompt.

**Do not use** for: single-word glosses (use a dictionary), OCR, or transliteration.

Body fields (all `input_*` default to `""`; at least one must be non-empty):

| Field | Type | Default | Notes |
| --- | --- | --- | --- |
| `input_tibetan` | string | `""` | Unicode or Wylie |
| `input_chinese` | string | `""` | Classical Chinese |
| `input_pali` | string | `""` | IAST / Roman |
| `input_sanskrit` | string | `""` | Devanagari or IAST |
| `context` | string | `""` | Glossary, prior sentences, register notes — anything the model should know first |
| `focus` | enum | `"equal"` | `equal` \| `tibetan` \| `chinese` \| `pali` \| `sanskrit` |
| `target_language` | string | `"english"` | Free-form label, **not** ISO. `"english"`, `"german"`, `"modern chinese"`, `"french"` |
| `style_instruction` | string | `"balanced"` | Read **verbatim** by the model — write it like an instruction to a human translator |

Response: `{"translation": "<text>"}`. No metadata, no per-witness breakdown.

**Style instruction templates** — pick or adapt one:

- `"balanced"` — fluent but faithful, light parenthetical glosses.
- `"hyper-literal: preserve every Sanskrit compound, give the original term in parentheses on first occurrence, no editorial smoothing"`
- `"fluent and readable, modern English prose, omit technical glosses, suitable for a general reader"`
- `"academic register, IAST for Sanskrit names, footnote-style bracketed insertions for clarifications"`
- `"matches the published Reading Room translations of the Tibetan canon"`

**Latency**: 3–8 s typical, up to ~60 s for long inputs. Don't set `--max-time`
below 90 s. Cloudflare upstream caps at 100 s → 524.

### 2. /primary/ — canonical corpus search

Use when: the user wants to find passages in the canonical Buddhist corpus
(Kangyur, Tengyur, Taishō, Pali Nikāyas, Sanskrit critical editions) by
meaning or by exact text. Returns matched passages with canonical segment IDs
and deep-links into the DharmaMitra reading room.

Body fields:

| Field | Type | Default | Notes |
| --- | --- | --- | --- |
| `search_input` | string | **required** | Query in any canon language, English, or romanized form |
| `input_encoding` | enum | `"auto"` | `auto` \| `tibetan` \| `wylie` \| `dev` \| `iast` \| `hk` |
| `search_type` | enum | `"semantic"` | `regular` \| `semantic` \| `semantic_only` — see below |
| `semantic_type` | enum | `"both"` | `paragraph` \| `both`. Rarely worth changing. |
| `filter_source_language` | enum | `"auto"` | `auto` \| `bo` \| `sa` \| `zh` \| `pa` \| `all` |
| `filter_target_language` | enum | `"all"` | Same set. Restricts the matched parallels' language. |
| `source_filters` | object | `null` | See below |
| `do_ranking` | bool | `true` | **For agent use, pass `false`** — the final ranker is tuned for the browser UI; we don't need it for LLM consumption |
| `max_depth` | int | `200` | **For agent use, pass `30`** — 200 is tuned for the browser-UI pagination |

`source_filters` (all optional):

```json
{
  "include_files":       ["BO_K01_D0006"],
  "include_categories":  ["vinaya", "sutra"],
  "include_collections": ["kangyur", "tengyur"],
  "segmentnr":           "BO_K01_D0006:42b-3"
}
```

Passing `segmentnr` is a direct lookup; `search_input` is ignored but the
field is still required (pass the segmentnr as a placeholder).

**Choosing `search_type`:**

- `semantic` (default) — lexical + vector via English pivot. Best general-purpose mode.
- `regular` — lexical only. Use for proper-name searches, exact phrase lookups, anything the user typed expecting verbatim hits.
- `semantic_only` — skips lexical. Use when the query script doesn't match the filter language (e.g. Wylie query against Sanskrit-only filter) — the lexical path produces false positives there.

If unsure: default to `semantic`. Noisy → retry with `regular`. Cross-script
query → escalate to `semantic_only`.

**Response shape** (one hit):

```json
{
  "segmentnr":      "BO_K01_D0006:42b-3",
  "all_segmentnrs": ["BO_K01_D0006:42b-3", "BO_K01_D0006:42b-4"],
  "lang":           "bo",
  "source":         "BO_K01_D0006",
  "title":          "འདུལ་བ་གཞི། (Vinayavastu)",
  "text":           "<matched passage>",
  "summary":        "...",
  "src_link":       "https://dharmamitra.org/nexus/db/bo/BO_K01_D0006/text?active_segment=BO_K01_D0006:42b-3",
  "text_new":       { "...": "overlaps with .text" },
  "vector":         [/* 768+ floats */]
}
```

**Always strip `vector` and `text_new`** before passing results to a model.
The `--trim` flag on `primary-search.sh` does this for you, or pipe through
`./scripts/trim-primary.sh`.

`segmentnr` prefixes are reliable: `BO_` Tibetan, `SA_` Sanskrit, `PA_` Pali,
`ZH_` Chinese. Use `src_link` verbatim when citing — don't construct your own
URL.

---

## OCR (`api-search/ocr`)

When the user's source is a scan rather than text, `./scripts/ocr.sh` turns a PDF or a page image into
text first. It is the same OCR as on dharmamitra.org: unauthenticated, and run as a job on the server.

```bash
./scripts/ocr.sh scan.pdf --out sources/mytext.bo.txt
./scripts/ocr.sh edition.pdf --model surya-mitra --iast --out sources/mytext.sa.txt
```

| Option | Meaning |
| --- | --- |
| `--model auto` (default) | Looks at the pages and picks one of the two below |
| `--model bdrc-mitra` | Tibetan: pecha and modern print, dbu can and dbu med (BDRC's Yigdzin model) |
| `--model surya-mitra` | Sanskrit and other Indic-script print (MITRA's fine-tune of Surya) |
| `--wylie` / `--iast` | Transliterate Tibetan to Wylie / Devanagari to IAST in the output |
| `--instruction TEXT` | Free-form note to the OCR, at most 1000 characters |
| `--out FILE` | Where the text goes (default: stdout) |

Under the hood: `POST /ocr/?model=…` with the file as multipart field `file` answers `202 {"job_id"}`;
`GET /ocr/status/<job_id>` gives `status` (`queued`, `processing`, `completed`, `failed`, `cancelled`),
`pages_processed`, `total_pages`, and on completion either `result.extracted_text` or
`result_download: true`, in which case the text is at `GET /ocr/result/<job_id>`. `POST /ocr/cancel/<job_id>`
stops a job. The script does all of this and prints page progress.

Limits: one PDF, JPEG, PNG or WebP per request; a page limit per request (the site names 200 pages for
Tibetan; past it the job fails with a message naming the limit: split the PDF); two running jobs per
network address and a daily quota (HTTP 429: wait, do not retry in a loop). Allow 1 to 3 seconds per page. The scan is uploaded to the server, so ask first when the user
has called the material confidential. The output is machine transcription: check a page against the image
before translating from it.

---

## DharmaNexus intertextuality (`api-db`)

`/primary/` finds passages by *meaning*. The **DharmaNexus** layer answers the
complementary question: once you *have* a passage or a whole text, what else in
the canon does it overlap with — precomputed, exhaustively, across languages.
This is the toolkit of the **intertextual-researcher** subagent. One wrapper,
`./scripts/nexus.sh`, with three live subcommands plus a local text-identifier.

Everything is keyed on a DharmaNexus **`filename`** (e.g. `SA_T07_vakobhau`) or a
**`segmentnr`**. Resolve titles/authors to filenames first.

### 0. `scripts/identify-text.py` — resolve a description to a filename (local, offline)

```bash
./scripts/identify-text.py "yasomitra abhidharma commentary" --top 5
./scripts/identify-text.py "madhyamakavatara" --lang bo --table
```

Reads a local cache of the whole corpus map (`data/corpus-index.json`), fuzzy-matches
(difflib, diacritics-insensitive) and returns ranked `filename` candidates. The cache
is built by `scripts/build-corpus-index.py` — automatically on first session via the
`SessionStart` hook, refreshed when it ages past 30 days, or on demand with
`./scripts/setup.sh --force`. **No network call** at match time. Always confirm a hit
by its `displayName` before building on it.

### 1. `nexus.sh menu <lang>` — the corpus map (`GET /menudata/`)

```bash
./scripts/nexus.sh menu sa                       # compact tree: collection → category → {displayName, filename}
./scripts/nexus.sh menu sa --meta SA_T07_yabhkvyu  # one file's rich metadata: date estimate, AI summary, translations
```
Use it to discover the exact `category` / `collection` labels for `table` filters, and
`--meta` to read a text's date and known translations before interpreting overlaps.

### 2. `nexus.sh table <filename>` — whole-text intersection (`POST /table-view/table/`)

The core macro-intertextuality view. **Start with `--agg`, but census with `--all` before concluding:**

```bash
./scripts/nexus.sh table SA_T07_vakobhau --agg          # quick survey — PAGE 0 ONLY (first 100 rows)
./scripts/nexus.sh table SA_T07_vakobhau --agg --all    # COMPLETE census — auto-paginates every page
./scripts/nexus.sh table SA_T07_vakobhau                # segment-level rows (aligned root/par text, score, langs)
```

The API returns 100 rows/page; a plain call (and `--agg` over it) sees only page 0. For a
densely-connected text that undercounts badly (e.g. 51 neighbours on page 0 vs. 700+ with `--all`),
and a rare target may not appear at all. Use `--all` whenever a count matters or you'd otherwise miss a
neighbour; it paces requests and backs off the endpoint's rate limit (429) automatically, and warns if
it hits the 10k-row cap. Rich filters are applied **server-side** — for a focused "does A relate to B"
question, `--include-files <B> --all` is both cheap and complete:

```bash
--include-files / --exclude-files A,B            # vs. specific text(s)
--include-categories / --exclude-categories ...
--include-collections / --exclude-collections ...
--languages bo                                   # restrict parallels' language
--par-length 50 --score 70                       # only substantial, high-confidence overlaps
--sort position|length   --page N                # 100 rows/page
```

### 3. `nexus.sh matches <segmentnr> …` — segment-level parallels (`POST /matches/`)

```bash
./scripts/nexus.sh matches SA_K02_sspp2_3u:7287 SA_K02_sspp2_3u:7288
./scripts/nexus.sh matches --agg SA_K02_sspp2_3u:7287
```
Every precomputed parallel for the given segments, with aligned `root_text`/`par_text`,
`score`, and each parallel's `par_segnr` + text name. This is the unit you trade with the
philologist: a single verse traced outward.

**Gotcha:** a `table` call can return **0 rows** for a real, correctly-identified file whose
overlaps were never precomputed. 0 ≠ "no relationship" — fall back to the root/base text, or
to `matches` / `/primary/` on the text's segments, and say which path you used.

---

## Workflows

### Translation workflow

Iterative, page by page through a long document. Each API call's `context`
field carries forward the user's existing translation of *this* document so
terminology, register, and voice stay coherent across the whole text. The
`context` field is what makes this work; treat it as a first-class input,
not a metadata slot.

1. **Locate sources & references.**
   - Source(s): typically a file under `sources/`, possibly in multiple canon languages (one file per language, named `<work>.<lang>.txt`). Or text the user pasted.
   - References: scan `references/` for prior translations (especially any partial translation of *this* work the user has already done), glossaries, named-entity lists, register notes. Plain text and Markdown work directly. For .docx, .pdf, .epub, use the **reference-reader** subagent to extract them first.
2. **Build a translation brief.** Distil from the references: target language, register/style, terminology choices (Skt. *dharma* → "Dharma" not "phenomena", etc.), proper names. Write the brief to `output/translations/<work>.brief.md` so subsequent passes can re-read it.
3. **Chunk the source.** Aim for **3–5 sentences (~80–150 source words) per chunk**. Break on sentence boundaries. If the text has natural units (śloka, gāthā, sūtra section markers), use those. Never cut mid-sentence. **Within each chunk, format the source as one sentence per line** — the DharmaMitra translation backend prefers this layout (improves sentence alignment and translation-example lookup). In the JSON body, the newlines appear as `\n` inside each `input_*` string.
4. **Iterate, one chunk at a time.** For each chunk, POST to cat-translate with:
   - All available `input_*` witnesses for that chunk.
   - `context`: built in priority order (cap ~400 words):
     1. **Rolling prior translation of this document** — the last ~1–2 pages (3–5 chunks) you already produced into `output/translations/<work>.md`. Quote as translated prose. This is what makes each chunk read as if written by the same translator as the previous one.
     2. **User-supplied prior translation of this work**, if any reference file covers passages adjacent to the current chunk. Gold when available.
     3. **Glossary entries** for terms in the current chunk.
     4. **Named-entity decisions** relevant here.
     5. **One-sentence register reminder**, if room remains.
     If you have to drop items, drop from the bottom — rolling prior translation outranks glossary, because glossary is implicit in any prior translation that uses those terms.
   - `focus`: `"equal"` unless the user nominated a base text.
   - `style_instruction`: the style line from the brief (write it verbatim — the model reads it as instruction).
5. **Append, don't rewrite.** Write to `output/translations/<work>.md` incrementally: each chunk as source-then-translation, with a small header noting model parameters. The translator agent rereads this file on the next chunk to build the rolling context — so don't rewrite the format mid-run.
6. **Pause every ~5 chunks** to report progress and let the user adjust terminology or style before drift compounds. Translation drift is the single biggest failure mode of long-running translation runs — short feedback loops are cheap. When the user corrects terminology mid-run, *write the correction into the brief* before resuming so the next context build picks it up.

### Research translation (`/research-translate`)

Here **you** translate, and the APIs are research tools. Procedure in `.claude/agents/research-translator.md`.
Per paragraph (about 500–900 source characters), you get **3 search calls and 3 dictionary calls on separate
budgets**, each call a batch:

```bash
./scripts/research.py search --passage <work>-p003 --lang bo "<query>" "<query>"   # BM25 hits + aligned English + cross-language parallels
./scripts/research.py dict   --passage <work>-p003 --lang bo "<word>" "<word>"     # MITRA dictionary entries
./scripts/research.py budget --passage <work>-p003
```

`search` = `/primary/` with `search_type: "regular"`, `do_ranking: false`, `include_vectors: false`,
`max_results` + one `/api-db/matches/` call for the hits. `dict` = `dictionary.dharmamitra.org/api/summary`
(Tibetan, Sanskrit). Chinese is answered via `/api/entry` with its Tibetan and Sanskrit equivalents. Research
results are evidence from other passages: choose what fits the context, never copy wholesale. Do not call
cat-translate in this recipe.

### Document translation (`/document-translate`)

Whole texts, translated by you as scholarly translation: the same 3 + 3 research loop per chunk, plus document
context (two previous chunks, outline, growing `glossary.md`), analysis written before rendering, completeness
check, an independent reviewer subagent, footnote categories G V D Q L U, and ⟦?⟧ markers. Procedure and project
layout (`output/documents/<work>/`) in `.claude/agents/document-translator.md`.

### Philology / critical edition

1. **Anchor passage.** User points to a passage (paste or `sources/<work>:lines`). If it has multiple language witnesses, note them all.
2. **Find parallels.** Call `/primary/` with the passage text:
   - `search_type: "semantic"` first.
   - `filter_source_language: "all"` (or `"auto"` if the script is unambiguous).
   - `max_depth: 30`. Bump to 50 only if the user asks to scan widely.
   - Pipe through `--trim` or `trim-primary.sh`.
3. **Triage hits.** Group by `source`/`title`. The same canonical passage will often appear in several collections (e.g. a verse cited in a commentary). Note `segmentnr` and `src_link` for citation.
4. **Compare witnesses.** For each parallel, line up against the anchor. Flag:
   - **Variant readings** — same place in text, different wording. Quote both, cite both segmentnrs.
   - **Possible emendations** — readings where one witness is clearly better-fitting (meter, grammar, sense, attestation by a translation). Write the emendation explicitly: "read X for Y, supported by Z".
   - **Lacunae / pluses** — missing or added material in one branch.
5. **Drill in on suspect words.** If a single word looks corrupt, do a follow-up `/primary/` with `search_type: "regular"` and that word (or its likely original form) as `search_input`. Restrict by language if you can.
6. **Optional: stylised back-translation.** For each variant, run `cat-translate` with `focus` set to that witness's language and `style_instruction: "hyper-literal: preserve every compound, give the original term in parentheses on first occurrence, no editorial smoothing"`. This is what the witness *says*, in English, for the apparatus.
7. **Write the apparatus.** Output to `output/critical-editions/<work>.md`. One section per anchor passage, with: anchor text, parallels list (segmentnr + src_link), variants table, emendations proposed, notes.

### Intertextuality / corpus mapping

For the **intertextual-researcher** subagent. Where philology drills *into* a passage,
this maps *outward* from a text or segment to everything in the canon it touches.

1. **Identify the text.** Resolve the user's title/author/description to a `filename`
   with `./scripts/identify-text.py "<description>"`. Confirm by `displayName`. If the
   user gave a passage, get its `segmentnr`s via `/primary/` first.
2. **Frame macro / micro / comparative.**
   - *Macro* (how does this text sit in the canon) → `nexus.sh table <filename> --agg`.
   - *Micro* (where does this verse travel) → `nexus.sh matches <segmentnr> …`.
   - *Comparative* (text A vs. text B / vs. a category / collection) → `table` with
     `--include-files` / `--include-categories` / `--include-collections`.
3. **Survey with `--agg`, then drill.** Read the aggregate (which texts, how much, how
   strong) before pulling segment-level rows. Don't dump every row.
4. **Cross the language boundary deliberately.** Use `--languages` and read `tgt_lang`;
   a cross-language parallel means transmission/translation, not just shared source.
5. **Interpret with `score` + `par_length`** (long+high = substantive; short+high = stock
   phrase) and `menu --meta` dates for direction of borrowing — mark direction as a suggestion.
6. **Hand seams to the philologist.** Where a parallel *differs* from the anchor, that's a
   variant — recommend a critical-edition pass on those segmentnrs, one passage at a time.
7. **Write the report** to `output/intertextuality/<work>.md`.

### Direct segment lookup

`/primary/` with `source_filters.segmentnr` set. `search_input` must still be
present (Pydantic requires it) — pass the segmentnr itself as the placeholder.
Use this when you have a citation and want the surrounding text. Note: this
endpoint returns the matched segment only, not adjacent context. For
before/after, you'd need a passage-detail endpoint that isn't in this kit.

### From a scan (`/ocr`)

1. Run `./scripts/ocr.sh <scan> --out sources/<work>.<lang>.txt` (split PDFs over about 200 pages and
   run the parts one after another).
2. Compare the first page of the output with the page image; if it is poor, name the other model.
3. Carry on with the translation, philology or intertextuality workflow on the text in `sources/`.

---

## Defaults you should follow

- Chunk size for translation: **3–5 sentences**, ~80–150 source words.
- `max_depth` on `/primary/`: **30** for agent use. Bump only on explicit request.
- `do_ranking` on `/primary/`: **`false`** for agent use. The ranker is browser-UI-tuned; an LLM consuming the raw hits doesn't need it and skipping it is faster.
- `focus`: **`equal`** unless the user nominates a base text.
- `style_instruction`: derive from the user's brief, or default to `"balanced"`. Write it as prose, not as a tag.
- `target_language`: always a label string (`"english"`, not `"en"`).
- Always pipe `/primary/` responses through `--trim` before reading the JSON — the `vector` field will otherwise wreck your context window.
- Cite using the returned `src_link`. Don't construct DharmaMitra URLs.
- OCR: leave `--model` on `auto`, write the text to `sources/<work>.<lang>.txt`, and run the parts of a split PDF one at a time.
- Intertextuality: resolve a title to a `filename` with `identify-text.py` and **confirm it by `displayName`** before any `nexus.sh` call. Always run `nexus.sh table` with `--agg` first, then drill.

## Anti-patterns

- Don't translate a 5 000-word chapter in one cat-translate call. The synthesis is multi-source per call, not a chunker.
- Don't set `--max-time` below 90 s.
- Don't drop `max_depth` to `200` just because that's the API default — for LLM consumption it's wasteful.
- Don't lose the per-witness segmentnr when citing — that's the philological audit trail.
- Don't strip `summary` from `/primary/` results before triage; it's often the only signal that a hit is a quotation in a commentary vs. the canonical text itself.
- Don't read an empty `nexus.sh table` result as "no intertextual relationship" — not every text's overlaps are precomputed, and a mistyped filter `filename` silently returns 0. Confirm the ID, then fall back to the root text or to `matches` / `/primary/` on its segments.
- Don't draw a count or a yes/no from a non-`--all` `table` — bare results are page 0 only (100 rows) and can undercount by 10×. Census with `--all`, or filter server-side with `--include-files <B> --all`.
- Don't translate from OCR output you have not compared with the page image, and don't start several `ocr.sh` runs at once: the server allows two jobs per network address.
- Don't dump every row of a large `table` result into the report — lead with the `--agg` shape, then quote the parallels that carry the argument.

## Folder layout

```
.claude/
  agents/        — specialised subagents (translator, research-translator, document-translator, philologist, intertextual-researcher, …)
  commands/      — slash commands (/translate, /research-translate, /document-translate, /find-parallels, /intertextuality, /ocr, /identify-text, …)
  settings.json  — permissions allowlist + SessionStart hook that builds the corpus index
scripts/         — wrapper scripts: cat-translate.sh, primary-search.sh, nexus.sh (intertextuality), ocr.sh (scans to text),
                   research.py (search + dictionary tools with per-paragraph budgets),
                   identify-text.py + build-corpus-index.py + setup.sh (local text ID)
sources/         — user drops source texts here (one file per language)
references/      — user drops reference translations, glossaries, style guides
output/          — your written output: translations/, documents/, critical-editions/, intertextuality/
data/            — generated cache (corpus-index.json); .gitignored, rebuilt on demand
examples/        — sample request bodies for the endpoints
```

When the user opens this folder for the first time and asks "what can you do
here?", point them at `README.md` and offer to walk through `examples/`.
