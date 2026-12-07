---
name: identify-sanskrit-fragment
description: Identify the text of a Sanskrit manuscript fragment (Central Asian, Gilgit, Nepalese or other) from its transliteration, using only the public DharmaMitra search and DharmaNexus through this kit's scripts. Use when the user gives a broken transliteration and asks what text it is, where its parallel stands in Chinese, Tibetan or Pāli, or whether an identification holds. Covers preparing the query, the search routes, reading the match, grading it, checking prior work, and the known pitfalls.
---

# Identifying a Sanskrit fragment with DharmaMitra

The user has a fragment in roman transliteration: a few broken lines, each with a handful of legible words.
The goal is to say which text it is, where the passage stands, and how sure that is. Everything here runs on the
public DharmaMitra endpoints through this repository's scripts (`scripts/primary-search.sh`, `scripts/nexus.sh`,
`scripts/cat-translate.sh`); no account, no local library. Read `CLAUDE.md` for the endpoints' fields.

The method has two halves that must not be confused. **Search proposes a place. Reading decides.** A hit, however
high it ranks, is only a place to read the fragment against. Most wrong identifications come from skipping the
second half.

## 1. Prepare the fragment

Keep the transliteration as given, with its line numbers and sides, in a file. From it make a *search form*:

- remove the editorial signs: `[ ]` (damaged), `( )` (restored), `< >`, `{ }`, `///` (broken edge), `+` and `..`
  (lost or illegible akṣaras), `=` and `-` used for sandhi and line breaks, `|`, `·`, `O` (string hole), `*` (virāma);
- drop akṣaras that stand alone and words of one or two letters; keep word order;
- do not join the lines into one sentence: a gap of unknown length lies between them;
- keep restorations by the editor out of the search form, or try with and without them. A restoration is already
  an interpretation.

Note what kind of text the legible words suggest (sūtra prose with vocatives and `bhagavān`; verse; Vinaya with
`āpatti`, `anāpatti`; Abhidharma with questions and counts; a commentary citing words with `iti`; a stotra; a
dhāraṇī). This decides which corpora to search first and is itself a result when nothing more can be said.

## 2. Search: three routes

Use all three; they fail on different fragments. For each call pass `"do_ranking": false, "max_depth": 30` and
`--trim` (a call then returns some 70 to 100 passages). Search one language per call, and set it with
`filter_source_language`: without it the hits come from all four languages mixed, and `filter_target_language`
does not restrict them (tested on the public service, December 2026).

**Route A: the Sanskrit itself, exact.** For a fragment whose text survives in Sanskrit.

```bash
echo '{"search_input":"<two to four distinctive words in sequence>","search_type":"regular",
       "filter_source_language":"sa","max_depth":30,"do_ranking":false}' | ./scripts/primary-search.sh --trim
```

Choose words that are rare and stand together on one line of the fragment. Stock words (`bhagavān`, `bhikṣavaḥ`,
`tena khalu samayena`) find everything. Try several lines; a text is found when different lines land in the same
passage in the right order.

**Route B: by meaning, through English.** For a fragment whose text survives only in Chinese or Tibetan, and as
a second opinion for the others. Search with two queries, a plain English rendering of what is legible and the
cleaned Sanskrit itself: neither is reliably the better one.

1. Render the fragment into English yourself, line by line, translating only what is legible. Do not smooth the
   gaps over and do not let any guess at the text's identity colour the rendering: make it before looking at
   any hit. Keep technical terms literal ("sphere of infinite space", "cessation through discernment").
2. Search with it, once per language:

```bash
echo '{"search_input":"<the English rendering>","search_type":"semantic_only",
       "filter_source_language":"zh","max_depth":30,"do_ranking":false}' | ./scripts/primary-search.sh --trim
```

   then the same with `"bo"`, `"pa"` and `"sa"`.
3. Repeat with the cleaned Sanskrit of step 1 as `search_input`.

What to expect: on 56 Central Asian fragments whose Chinese place was already known, the English rendering put
the right Taishō passage first for 24 and among the first thirty for 52 (a private instance of the same search).
On the public service, for three such fragments, the right Chinese passage came 1st, 7th and 31st from the
English and, for the two tried, 1st and 23rd from the Sanskrit. So read the whole list, not the top hit, and
look for a text that returns with several passages close together.

**Route C: the Sanskrit against Pāli, by meaning.** Sanskrit and Pāli are close enough that the cleaned
Sanskrit works as a query: `"search_type":"semantic_only","filter_source_language":"pa"`. Useful for Āgama
fragments; the Pāli sutta then leads to the Chinese parallel and the reverse. In the same test the right sutta
came first for all three fragments this way.

For every route keep a note of the query and the hits (`segmentnr`, title, the text returned), so the search can
be repeated and reported.

## 3. Read the match

For each candidate place, get the passage in full with what stands before and after it, not the snippet. A
fragment usually covers more than one segment, and its two sides lie some distance apart in the text. The text
view of DharmaNexus returns the hundred segments around a given one (the file name is the part of the
`segmentnr` before the colon; `page_size` must be 100 or more):

```bash
curl -sS -X POST https://dharmamitra.org/api-db/text-view/text-parallels/ -H 'Content-Type: application/json' \
  -d '{"filename":"ZH_T01_0026_045","active_segment":"ZH_T01_0026_045:0709c08_15","page_size":100,"include_matches":false}' \
  | jq -r '.items[] | "\(.segnr)\t\([.segtext[].text] | join(""))"'
```

The answer names its `page`. For the neighbouring hundred ask for `"page": <n±1>` without `active_segment`,
with the file name of the whole text (for a Taishō text the name without the fascicle number, `ZH_T01_0026`); an
answer with `total_pages` 0 means the file name was not the right one.
The direct lookup of `/primary/` by `source_filters.segmentnr` did not return the segment when tested; do not
rely on it. The hit's `src_link` opens the same place in the reading room for the user.

Then lay the fragment beside the passage and pair them, line by line:

```
A1  ākiñcanyāyatanopagānāṃ devānāṃ      = 無所有處天
A3  samāpattisukhaṃ pratyanubhavanti    = 受…定樂
B5  pūrvaṃ samādhis tataḥ paścāt tatropapattiḥ = 先此行定然後生彼
```

Rules for the pairing:

- pair only legible words, with the words of the passage that actually answer them; quote both exactly;
- the pairs must come in the same order in the fragment and in the passage (or the two sides in reverse order,
  which only means recto and verso were assigned the wrong way);
- the distance between pairs must fit the line length of the fragment;
- look for what does *not* fit: a legible word with no counterpart, a name that differs, a count that differs.
  Report these too.

When the parallel is Chinese or Tibetan and you need help with its wording, `cat-translate.sh` gives a working
translation; check terms in the dictionary (`scripts/research.py dict`). Do not pair against the translation;
pair against the original.

## 4. Grade it

Use these grades and say which one applies:

- **Identified.** Several distinctive correspondences, on more than one line, in the right order, with nothing
  legible that contradicts. Distinctive means: not a formula that recurs across texts. For a text with several
  versions, say which version the wording follows and where it departs.
- **Plausible.** The content and some wording agree, but the correspondences are few, or generic, or one legible
  word does not fit. Say what is missing.
- **Type of text only.** The words show the genre or topic (a list of the factors of the path, a Vinaya ruling
  on robes) but fix no passage. Say that, and name no place.
- **Not identified.** Nothing held. Record what was searched, so the next person need not repeat it.

Where two places fit equally (the same simile in two sūtras, a formula repeated for each of six senses), name
both and leave it open. Do not choose.

## 5. Parallels in other languages

Once a place holds, ask DharmaNexus for the stored parallels of its segments:

```bash
./scripts/nexus.sh matches <segmentnr> [<segmentnr> …]
./scripts/nexus.sh matches --agg <segmentnr>
```

and run Route B or C against the languages not yet covered. Read each parallel against the fragment as in
step 3: a parallel version often differs exactly where the fragment is legible, and that difference shows which
recension the fragment belongs to. Report a parallel as "partly" when it shares the frame but not the statement.

A parallel shown to the user should be the stretch that answers the fragment, with the answering words marked,
not the whole sūtra.

## 6. Check prior work before calling anything new

An identification is new only if nobody has made it. Before saying so:

- read the catalogue entry of the fragment itself, in full, including its notes;
- check the addenda and corrections in every later volume of the same catalogue, and the index of identified
  texts in the latest volume;
- check whether fragments from the same manuscript (same hand, same number range, joins named in the entry) are
  identified; the fragment then very likely belongs to the same text;
- search the literature for the catalogue number.

If the user cannot reach a volume, say which one was not checked. If the identification was made before, report
it as theirs, with the reference, and mark only what you add (a more exact place, a further parallel, a join).

## 7. Pitfalls

- **Stock phrases.** Attainment formulas, the opening and closing of sūtras, lists of the aggregates or senses
  stand in hundreds of places. A match on them alone identifies nothing.
- **Rank and score are not evidence.** Search by meaning returns thirty passages for any query. The right one
  is often not first, and the first is often wrong.
- **No hit does not mean no text.** Not every text held by DharmaNexus is returned by the search, and many texts
  are not held at all. If a text is suspected, find its file (`scripts/identify-text.py`, `nexus.sh menu`) and
  read it directly.
- **The snippet is not the passage.** Hits are cut to a few hundred characters; the correspondence may begin or
  end outside them.
- **Numbering.** DharmaMitra's Pāli follows SuttaCentral numbering; printed references often follow the PTS
  edition (AN 3.114 PTS is AN 3.116 there; SN 35.203 is 35.244). Compare by content, cite volume and page.
- **The catalogue text may be wrong.** OCR of a printed catalogue merges entries and loses diacritics; an
  editor's restoration may rest on a wrong guess at the text. Go back to the printed transliteration.
- **Do not reason from the hoped-for answer.** If the user proposes a text, test it like any other candidate
  and say plainly when the wording does not hold.

## 8. Report

Give, for each fragment: the grade; the text and the exact place (edition, page, line, or Taishō number, page,
column, line; the DharmaMitra `src_link` as given); the pairs, line by line; what does not fit; the parallels in
other languages, each marked full or partial; who identified it before, if anyone; what was not checked.
Keep the fragment's transliteration unchanged in the report.

Use the public service with consideration: one query at a time, keep the responses on disk and reuse them,
honour `Retry-After`, and ask the user before running more than a few dozen fragments in one go.
