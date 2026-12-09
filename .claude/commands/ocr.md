---
description: Turn a scanned PDF or page image into text with DharmaMitra's OCR (Tibetan dbu can and dbu med, Sanskrit and other Indic scripts), ready to translate or search.
argument-hint: <path to a PDF or image> [model, Wylie / IAST, where to save]
---

User's request: $ARGUMENTS

Do this yourself; there is no subagent for it.

1. **Check the file.** One PDF, JPEG, PNG or WebP per run. If the PDF already has a good text layer (`pdftotext file.pdf - | head` shows real text in the right script), say so and ask whether OCR is still wanted. The scan is uploaded to DharmaMitra's server: if the user has said the material is confidential, ask before sending it.
2. **Pick the model.** Leave it on `auto` unless the user names one or the result is poor: `--model bdrc-mitra` for Tibetan (pecha, modern print, dbu med), `--model surya-mitra` for Sanskrit and other Indic-script print. `auto` looks at the pages and chooses between the two.
3. **Long PDFs.** Count the pages first (`pdfinfo file.pdf`) and tell the user roughly how long it will take: 1 to 3 seconds per page, so a 60-page PDF is a minute or two. Up to about 200 pages go in one request. For a longer PDF, or when the server answers that the file has too many pages, cut it into parts of 100 pages (`qpdf --split-pages=100`, or `pdfseparate`/`pdfunite` from poppler), run the parts **one after another** (the server allows two jobs at a time per network address), and join the texts in order. For a run over 30 minutes raise `--timeout`.
4. **Run it**, writing into `sources/` with the language suffix so that the translation commands can pick the text up:

```bash
./scripts/ocr.sh scans/mytext.pdf --out sources/mytext.bo.txt
./scripts/ocr.sh scans/edition.pdf --model surya-mitra --out sources/edition.sa.txt
```

   Add `--wylie` for Tibetan in Wylie, `--iast` for Devanagari in IAST, only when the user asks for transliteration: the translation and search endpoints take Unicode Tibetan and either Devanagari or IAST. A page takes a few seconds; the script prints page progress and waits.
5. **Check the result before building on it.** Read the first page of the output next to the page image and count clear errors: wrong script, missing lines, repeated lines. Tell the user what you see. If it is poor, run once more with the other model named.
6. **Report**: the output path, pages read, the model, and that this is machine transcription that has not been proofread. Then offer the next step (`/translate`, `/research-translate`, `/find-parallels` on a passage from it).

If the server answers 429, a job from this network is still running or the daily limit is reached: wait and try again, do not loop. If the job fails saying the file has too many pages, split it (step 3).
