# History

Everything that was tried to replace `gemma-4-31b-it` for **schedule time**, in the order it happened. [README.md](README.md) describes the job, the [cases](README.md#cases) and the [scores](README.md#scores), and what is used now. Add new steps at the end of the table, with a section below it when there is more to say.

The rules and everything built on them are no longer in the directory: `rules.py`, `classifier/`, `finetune/` and the strategies `extract`, `ampm` and `rules` of `benchmark.py` with their prompts. The code, its training data and the commands to run it are in git history, last present in commit `369a984`:

```bash
git show 369a984:docs/local-models/rules.py
git show 369a984:docs/local-models/README.md    # how to run it
```

## Overview

Percentages are correct answers unless they say "harmful", which is a wrong time or text that the user would see. `real`, `realistic` and `ampm` are the groups of cases with 224, 150 and 124 schedules. Differences of less than about 10 points can be chance. The steps marked "until 2026-12-23" are listed in the order of the first report; their exact order was not recorded.

| Date | What was changed | Effect, measured before → after | Decision and why |
|---|---|---|---|
| until 2026-12-23 | [12 small models](#models) only find the time, and code computes and removes it, instead of the model doing everything | On 30 texts: Gemma 4 E2B 83% → 90%, Qwen3.5 4B 40% → 87%, Kanana 1.5 2.1B 17% → 73% | Leave computing and removing the time to code: rewriting the text is what small models do worst |
| until 2026-12-23 | [Rules](#rules-without-a-model) instead of a model | `real`: 97.8% with today's model → 95.5% with the rules, harmful 2.2% → 3.1% | Use a model only for what the rules cannot judge: they beat every local model tried, and run instantly |
| until 2026-12-23 | [Prompt tuning](#prompt-tuning-is-this-a-real-time) for small models that reject fake times | Real times rated above fakes: 93% with the best single question → 94% with several combined | Not adopted: this kept about 96% of the real times but rejected only about half of the fakes |
| until 2026-12-23 | [Four prompts](#one-prompt-or-one-per-question), one per question, instead of one for everything | Real schedules with a time, 40 texts: Gemma 4 E2B 60.0% → 67.5%, Kanana 82.5% → 12.5% | Not adopted: no general win, and both stay below the rules |
| until 2026-12-23 | Gemma 4 E2B and Kanana [decide AM or PM](#am-or-pm) instead of the rules | `ampm`: 63.7% → 62.9% and 62.1%. `real`: 95.5% → 94.6% and 91.1% | Not adopted: worse on real schedules and no better on `ampm` |
| until 2026-12-23 | A [fine-tuned classifier](#fine-tuned-classifier) (KLUE-RoBERTa base, average of 3 runs) rejects fake times | `realistic`: 86.7% → 93.1%, harmful 11.3% → 6.0%. `real`: 95.5% → 94.5%, harmful 3.1% → 2.8% | Not adopted: it helps on written phrases, but real schedules hardly contain fakes, and there it drops a few real times |
| until 2026-12-23 | [Speed on a small server](#speed-on-a-small-server) when the model only finds the time instead of doing everything | Per call: Kanana 4–10 s → 1–3 s, Qwen3.5 2B about 19 s → 6 s, Qwen3.5 4B 35–42 s → 12–15 s | A few seconds are fine, because parsing runs in the background. Kanana is fast enough |
| 2026-12-23 | Gemma 4 31B on a 24 GB Mac instead of the API | Not scored: it needs 20.4 GB, too large for the GPU of that Mac | Use today's model only as the reference |
| 2026-12-23 | Gemma 4 E4B, Qwen3.5 4B, Granite 4.2 3B and Ministral 3 3B [decide AM or PM](#am-or-pm) instead of the rules | `ampm`: 63.7% → 62.9%, 54.8%, 50.8% and 50.0%. `real`: 95.5% → 95.5%, 87.5%, 64.7% and 64.7% | None beats the rules. Fine-tune a small text model instead |
| 2026-12-24 | A [fine-tuned Kanana](#fine-tuned-text-model) (average of 3 runs) decides AM or PM and rejects fakes | `ampm`: 63.7% → 88.4%. `realistic`: 86.7% → 91.1%, harmful 11.3% → 5.6%. `real`: 95.5% → 93.3%, harmful 3.1% → 3.1% | Promising, but 2 points below the rules on real schedules. Paused before the check in 4 bits, whose conversion failed |
| 2026-12-24 | [Hybrid](#hybrid-the-rules-decide-the-model-verifies): the rules decide, and Kanana in 4 bits changes their answer only when it is confident | Against the rules alone, `ampm`: 63.7% → 84.7%. `realistic`: 86.7% → 91.1%, harmful 11.3% → 7.1%. `real`: 95.5% → 93.9%, harmful 3.1% → 3.3% | Fix the rules first, then decide about the model: on real schedules it repairs nothing |
| 2026-12-24 | [Fix the known gaps of the rules](#fixing-the-rules) | New phrases of the same kinds: 56.7% → 96.7%. `real`: 95.5% → 99.6%, harmful 3.1% → 0.0%, but no longer independent. `realistic`: 86.7% → 88.0%. `ampm`: 63.7% → 63.7%. Hybrid on `real`: 93.9% → 97.6% | Only AM or PM and unknown names are left for a model |
| 2026-12-24 | Drop the rules | - | They are hard-coded and invite tuning to the benchmark; a small model shall do the whole job, like Gemma does today. |
| 2026-12-24 | Untuned Kanana does the whole job, with [better prompts](#prompts-and-steps-without-training) | `validation`: 24.6% with the production prompt → 24.3% with a better explanation, 51.4% with 12 examples, 60.6% with 40 | Only examples help. Wording changes nothing, and the best prompt is far from usable |
| 2026-12-24 | The same, with the job [split into steps](#prompts-and-steps-without-training) | `validation`, 40 examples: 60.6% in one step → 66.2% as a chain in one answer, 60.2% in two requests, 65.1% in four | Writing down the steps helps, asking several times adds nothing to it. Best without training: 69.7%, harmful 20.4% |
| 2026-12-24 | [Train](#training) Kanana on 2,557 written phrases | `validation`: 69.7% → 98.6%, harmful 20.4% → 1.1%. `real`, one step: 79.5% → 97.3%, harmful 16.1% → 2.2% | Training is what makes the difference |
| 2026-12-24 | Test with entries by [other writers and with changed times](#does-it-read-or-repeat) | Same trained model: `validation` 98.6% → `check` 97.3%, changed times 95.9%, time removed 100% | It reads the entry and does not repeat what it learned. `check` replaces `validation` for choosing, because it is harder |
| 2026-12-24 | One answer with four lines (`chain`) against [the bare result](#workflows-after-training) (`single`), both trained | `check`: 97.1% → 97.3%. Changed times: 97.4% → 98.5% of 1,032 | Keep `chain`: never worse, and better when the time does not fit the activity |
| 2026-12-24 | [Convert to one file](#as-one-file-on-a-cpu-server) of 1.4 GB (Q4_K_M) for a CPU server | `check`: 97.3% → 96.8%, 587 of 595 answers the same. Median 1.1 s per entry on 4 cores | Good enough to run without a GPU |
| 2026-12-24 | [Twice as many phrases](#more-phrases), 2,557 → 5,066, about the lives of 60 more people | `check`: 97.3% → 98.0% (chance is possible, p = 0.48). Changed times: 95.9% → **93.0%**, harmful 2.3% → 6.7% | More of the same is not enough: it now trusts the activity more than a written `am`. Write phrases in which the hour is not the usual one |
| 2026-12-24 | [984 phrases about unusual hours](#unusual-hours) and crowded entries, 5,066 → 6,050 | `check`: 98.0% → **99.0%**, harmful 1.5% → 0.8%. Changed times: 93.0% → **99.4%**, harmful 6.7% → 0.6% | Keep, and settle on this: `chain`, all phrases, 3 epochs. What the phrases say matters more than how many there are |
| 2026-12-24 | [Leave out answers the model is unsure of](#leave-out-unsure-answers) | `validation` and `check`: 99.0% → 98.6%, harmful 0.9% → 0.6% with a limit of 0.7 | Not adopted: it loses more right answers than it stops wrong ones |
| 2026-12-24 | The new model [as one file](#as-one-file-on-a-cpu-server), and a server that does not keep old prompts | `check`: 99.0% → 98.5%. Memory after 595 entries: 4.2 GB → 2.3 GB | Within the limits. Median 1.2 s per entry on 4 cores |
| 2026-12-24 | [Train it twice more](#final-scores) with other seeds, then score the sets nobody had looked at | `check`, average of 3 runs: 98.2%, harmful 1.2%. `sealed`: **98.9%**, 0.9%. `human`: **98.2%**, 0.2%. `real`: **97.8%**, 1.2%, today's model 97.8%, 2.2% | Every limit is passed, also as one file. Ready to be tried in the backend |
| 2026-12-25 | The job in [2 or 4 requests](#workflows-after-training), trained like `chain` | `check`: `chain` 97.3%, 2 requests 96.5%, 4 requests 96.6%. Another time: 95.9%, 89.8%, 90.7% | Keep `chain`. More requests cost more and are worse when the time does not fit the activity |
| 2026-12-25 | Look for what is still wrong with a [harder test](#a-harder-test), `hard`, written for this | The finished model, average of 3 runs: `check` 98.2%, `hard` **91.0%**. Entries about shifts 75.1%, others with a time 95.1%, without a time 97.8% | The weak spot is knowing when shifts begin and end. Write phrases about that |
| 2026-12-25 | [Average the weights](#average-of-the-runs) of the three runs | `validation` 98.9–99.3% → 99.6%. `check` 98.2% on average, 99.0% for the best → 99.0%. `hard` 91.0%, 91.7% → 91.3% | Removes the luck of a single run, not the gaps they share. Decided with the next model |
| 2026-12-25 | Train on [3,229 more phrases](#phrases-about-shifts), 1,311 of them about shift work | Same model, seed 0: `hard` 91.7% → **95.7%**, harmful 7.7% → 4.2%. Entries about shifts 75.5% → 89.7%. `check` 99.0% → 98.8%, `validation` 98.9% → 99.3% | Keep them. `hard` told what to write about, so a new sealed set of the same kind has to confirm it |
| 2026-12-25 | A [larger base model](#a-larger-base-model), Kanana 2 3B, on the same phrases | 2.1B → 3B: `hard` 95.7% → 96.0%, `check` 98.8% → 98.3%, `validation` 99.3% → 98.6%. No difference beyond chance | Stay with the 2.1B: smaller, faster, and a freer license |
| 2026-12-25 | [Train the last model](#final-scores-of-the-last-model): two more seeds on the 9,004 phrases, average the weights, score the sealed sets | Average of 3 runs, model before → last model: `sealed-hard` 94.0% → **95.5%** (p = 0.04), its entries about shifts 87.0% → **93.3%** (p = 0.03). `sealed` 98.9% → 98.8%, `human` 98.2% → 98.3%. `real` 97.8% → 96.6% (p = 0.17) | Every limit is passed. The average of the weights is the file for a server: `real` 97.8%, `sealed-hard` 96.3% |
| 2026-12-26 | [Four other ways to train it](#four-approaches-side-by-side), side by side on several machines: more phrases, fewer rounds, more room, dropout | `unseen`, a new test, average of 2 runs: last model **96.8%**, more phrases 95.9%, dropout 96.0%, fewer rounds 95.0%, more room 93.4% | None is better. The last model stays, and training ends here |

## How the work was split between model and code

The names in the tables below:

| In the tables | Strategy | What the model did | What code did |
|---|---|---|---|
| Model does everything | `generate` | Returned the times and the new text, with the production prompt | Validated the answer like the backend. This is the only one left in `benchmark.py` |
| Model only finds the time | `extract` | Copied the part of the text that is the time | Computed the time and removed that part |
| Model only decides AM or PM | `ampm` | Said 오전 or 오후, only when the hour is bare (`7시`) | Everything else |
| Rules only, no model | `rules` | Nothing | Everything; a bare 1–6시 is PM and 7–11시 AM, apart from a short list of activities |

"The rules" are `rules.py`: regular expressions and word lists that find, compute and remove times. All models ran in Ollama with a Q4 quantization, except the Qwen 0.8B and 2B (Q8), and except where a section says otherwise.

## Models

Share of 30 texts each model got right, asked in two ways. With so few texts, one text is 3 points, so only large gaps matter.

| Model | Download | Model does everything | Model only finds the time |
|---|---:|---:|---:|
| Gemma 4 E2B | 4.6 GB | 83% | 90% |
| Phi-4 mini 3.8B | 2.5 GB | 23% | 90% |
| Qwen3.5 4B | 3.3 GB | 40% | 87% |
| Ministral 3 3B | 3.0 GB | 57% | 83% |
| Granite 4.2 3B | 2.2 GB | 50% | 77% |
| Qwen3.5 2B | 2.7 GB | 20% | 77% |
| Kanana 1.5 2.1B | 1.5 GB | 17% | 73% |
| EXAONE 4.0 1.2B | 0.8 GB | 27% | 73% |
| LFM2.5 1.2B | 0.7 GB | 17% | 50% |
| HyperCLOVA X SEED 1.5B | 1.1 GB | 7% | 40% |
| Midm 2.0 Mini | 1.4 GB | 20% | 37% |
| Qwen3.5 0.8B | 1.3 GB | 20% | 33% |

- Rewriting the text is what small models do worst. They get much better when they only copy the time and code removes it, and code alone does that part better still.
- When choosing models: test the newest generation of a family at each size, skip a model whose successor exists, use Q4 for about 4B parameters, and check the license. EXAONE, HyperCLOVA X and LFM have their own terms.

## Rules without a model

Correct, then harmful, before the rules were [fixed](#fixing-the-rules):

| | Real (224) | Realistic (150) | AM or PM (124) |
|---|---:|---:|---:|
| **Gemma 4 31B via Gemini API (in use today)** | **97.8%**, 2.2% | not measured | not measured |
| Rules only | 95.5%, 3.1% | 86.7%, 11.3% | 63.7%, 36.3% |

- Finding the time and removing it did not need a model: the rules did it better than every local model tried, and ran instantly.
- They could not reject names that contain a time, and could not tell AM from PM when only the activity tells (`동창 모임 7시`).
- They also got 100% of `dev` and `holdout`. That says nothing: they were tuned on `dev`, and were changed after `holdout` was written, so it was no longer independent for them.

## Prompt tuning: is this a real time?

The rules proposed a time and the model only judged whether it was real (`치과 3시`) or something else (`3시세끼 재방송`). Every model was asked in up to ten ways on 91 phrases, 49 real and 42 fake: without examples, with examples, reworded, as a choice between four categories, and in two steps (explain, then judge). Many of the fakes were contrived, so use the table only to compare models. The score is the chance that the model rates a real time above a fake one: 100% is perfect and 50% is guessing.

| Model | Best score of one question style |
|---|---:|
| Gemma 4 E2B | 93% |
| Qwen3.5 4B | 90% |
| Kanana 1.5 2.1B | 86% |
| Ministral 3 3B | 85% |
| Granite 4.2 3B | 82% |
| Qwen3.5 2B | 79% |
| EXAONE 4.0 1.2B | 75% |
| Phi-4 mini 3.8B | 72% |

- Combining several question styles brought the best score to 94%. That kept about 96% of the real times but rejected only about half of the fakes, so prompt tuning alone was not enough.
- Examples in the prompt made Gemma worse.
- Thinking did not help enough. Gemma rejected 48% of the fakes instead of 29%, but kept 94% of the real times instead of 100% and took 13 times as long. On a pilot of 6 phrases, Qwen3.5 2B gave no answer within 1,500 tokens for any of them and Qwen3.5 4B for 2.

## One prompt or one per question

One prompt that asks for the times and the remaining text together, against four separate prompts: is there a time, which one, AM or PM, and what is left. Both used the same rules and the same examples. Correct answers, 40 texts per group:

| Texts | Gemma 4 E2B, all at once | Gemma 4 E2B, one by one | Kanana 1.5 2.1B, all at once | Kanana 1.5 2.1B, one by one |
|---|---:|---:|---:|---:|
| Real, with a time | 60.0% | 67.5% | 82.5% | 12.5% |
| Real, without a time | 97.5% | 90.0% | 70.0% | 90.0% |
| Realistic, with fakes | 57.5% | 60.0% | 70.0% | 40.0% |
| AM or PM from the activity | 50.0% | 60.0% | 72.5% | 25.0% |

- Splitting is not a general win. Gemma read the clock time better, but damaged the remaining text more often. Kanana got much worse at everything except saying that there is no time.
- Both stay below `rules.py`, so the script was not kept. Qwen3.5 4B was not measured.

## AM or PM

The rules found and removed the time, and the model answered only 오전 or 오후 for a bare hour. Correct on the 124 `ampm` cases:

| Who decides | Correct |
|---|---:|
| Always 7–11 AM and 1–6 PM | 58.9% |
| Rules with a short list of activities | 63.7% |
| Gemma 4 E4B | 62.9% |
| Gemma 4 E2B | 62.9% |
| Kanana 1.5 2.1B | 62.1% |
| Qwen3.5 4B | 54.8% |
| Granite 4.2 3B | 50.8% |
| Ministral 3 3B | 50.0% |

On the 224 `real` cases, where the hour alone usually tells, asking a model does not help: 95.5% with the rules and with Gemma 4 E4B, 94.6% with Gemma 4 E2B, 91.1% with Kanana, 87.5% with Qwen3.5 4B and 64.7% with Granite and Ministral.

This is one untuned prompt, which also states the default hours. Models may lean on that default too much. The model in use today has not been measured on `ampm`.

## Fine-tuned classifier

Small pretrained encoders, which only classify text, were fine-tuned for the same question as in the [prompt tuning](#prompt-tuning-is-this-a-real-time): is this a real time? The rules do the rest. Each base was trained three times with different seeds, on about 1,200 candidates. The runs differ only in the random seed.

**End to end**, on the 150 `realistic` cases:

| Base model | Parameters | Correct, run 1 | Run 2 | Run 3 | **Average** | Harmful, run 1 | Run 2 | Run 3 | **Average** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| None, rules only | - | - | - | - | **86.7%** | - | - | - | **11.3%** |
| **KLUE-RoBERTa base** | 110M | 88.7% | 95.3% | 95.3% | **93.1%** | 10.0% | 4.0% | 4.0% | **6.0%** |
| KoELECTRA small | 14M | 90.0% | 90.7% | 91.3% | **90.7%** | 8.0% | 8.0% | 8.7% | **8.2%** |
| mmBERT small | 140M | 88.7% | 89.3% | 89.3% | **89.1%** | 10.7% | 9.3% | 10.0% | **10.0%** |

**Classifier alone**, on held-out training phrases (207 real times, 41 fakes):

| Base model | Fakes rejected, run 1 | Run 2 | Run 3 | **Average** | Real times kept, run 1 | Run 2 | Run 3 | **Average** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| KLUE-RoBERTa base | 63.4% | 85.4% | 90.2% | **79.7%** | 99.0% | 99.0% | 99.0% | **99.0%** |
| KoELECTRA small | 63.4% | 65.9% | 82.9% | **70.7%** | 99.0% | 99.0% | 99.0% | **99.0%** |
| mmBERT small | 80.5% | 90.2% | 87.8% | **86.2%** | 99.0% | 99.5% | 100% | **99.5%** |
| KLUE-RoBERTa small | 90.2% | 92.7% | 80.5% | **87.8%** | 100% | 99.0% | 99.0% | **99.4%** |
| KoELECTRA base | 82.9% | 87.8% | 87.8% | **86.2%** | 99.5% | 99.5% | 99.5% | **99.5%** |

**Real schedules**, on the 224 `real` cases. There is almost nothing to reject, so the classifier does not help here and drops a few real times:

| Approach | Correct, run 1 | Run 2 | Run 3 | **Average** | Harmful, run 1 | Run 2 | Run 3 | **Average** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Gemma 4 31B via Gemini API (in use today)** | - | - | - | **97.8%** | - | - | - | **2.2%** |
| Rules only | - | - | - | **95.5%** | - | - | - | **3.1%** |
| KLUE-RoBERTa base | 95.1% | 95.1% | 93.3% | **94.5%** | 3.1% | 2.7% | 2.7% | **2.8%** |
| KoELECTRA small | 95.5% | 95.1% | 95.1% | **95.2%** | 3.1% | 3.1% | 3.1% | **3.1%** |
| mmBERT small | 95.5% | 95.5% | 94.6% | **95.2%** | 3.1% | 3.6% | 3.6% | **3.4%** |

- KLUE-RoBERTa base also did best, by a small margin, on the 91 phrases of the prompt tuning, which are in another style. KoELECTRA base did worst there, because it had learned the style of the training phrases.
- "Fakes rejected" varies so much because of the cut, the probability from which a time counts as real. It is set per run so that 99% of the 207 real times stay, which means that the three hardest real times decide it. For KLUE-RoBERTa base it came out at 0.03, 0.09 and 0.50, and the run with 0.03 let many fakes through. With a fixed cut of 0.50 the three runs reject 87.8–95.1%, but keep only 96.6–99.0% of the real times. There are also only 41 fakes, so each one is 2.4 points.
- The seeds differ by up to 7 points, so compare averages of several seeds, never single runs.
- Training phrases and `realistic` cases were written by the same kind of AI from similar lists of ideas. Close matches were removed, but expect a lower gain on new phrases. Fakes are also rare in real schedules: `0시축제` was the only clear one. The classifier would be worth its extra service only if fakes turned out to be common.
- Training took about 80 s per seed on a 4 GB GPU. On a CPU it was too slow to be practical. Using the trained model on a CPU has not been measured.
- `classifier/train.py` is a tidied version of the script behind these numbers. It also drops training phrases that resemble the newer cases, so expect slightly different results. It was checked with one run of KoELECTRA small (seed 0): 88.7% on `realistic` and 95.5% on `real`.
- On Hugging Face, KoELECTRA base is Apache-2.0 and mmBERT MIT, but the pages of KoELECTRA small and KLUE-RoBERTa name no license, so check their original repositories before adopting one.

## Speed on a small server

Measured on a low-spec server without a GPU, one call at a time:

| Model | Memory | Model does everything | Model only finds the time |
|---|---:|---:|---:|
| Kanana 1.5 2.1B | 2.1 GB | 4–10 s | 1–3 s |
| Qwen3.5 2B | 2.9 GB | about 19 s | about 6 s |
| Qwen3.5 4B | 3.7 GB | 35–42 s | 12–15 s |

Parsing runs in the background, so a few seconds are fine. The backend gives up after 120 s. Gemma 4 E2B has not been measured there.

## Fine-tuned text model

Kanana 1.5 2.1B (text-only, Apache-2.0, fast on the small server) was trained only on what the rules cannot judge. For each candidate the rules find, it answers 오전, 오후 or 아님 (not a time). The rules do the rest.

Correct, then harmful, as the average of three seeds:

| | Real (224) | Realistic (150) | AM or PM (124) |
|---|---:|---:|---:|
| Rules only | **95.5%**, 3.1% | 86.7%, 11.3% | 63.7%, 36.3% |
| Untuned | 79.5%, 17.9% | 79.3%, 18.0% | 66.1%, 33.1% |
| **Fine-tuned** | 93.3%, 3.1% | **91.1%**, 5.6% | **88.4%**, 11.6% |
| Fine-tuned, only decides AM or PM | 93.9%, 3.9% | 85.6%, 11.3% | 88.4%, 11.6% |

- The seeds differ by at most 1.6 points. The `ampm` cases are all hard ones, so expect a smaller gain on a normal calendar.
- On real schedules it misses 8 times instead of 3.
- A first run on the same data with 600 steps, a constant learning rate of 1e-4, LoRA scale 20 and no warmup collapsed and answered 오전 to almost everything, although its validation loss looked fine. Check the validation answers per label, not only the loss.
- The training phrases (`finetune/ampm.jsonl` and parts of `classifier/training.jsonl`) come from the same kind of AI as the written cases. Those resembling a case were dropped.

The settings behind these scores:

| | |
|---|---|
| Base model | `kakaocorp/kanana-1.5-2.1b-instruct-2505`, revision `7df4bc35ccd610e451809d7106e1c3cf82bfd44c`, not quantized |
| Data | `finetune/ampm.jsonl` and parts of `classifier/training.jsonl`: 1,163 questions to train, 175 to validate |
| LoRA | rank 8, scale 10 (`lora_alpha` 80 in PEFT), no dropout, all linear layers of the last 16 blocks |
| Training | Adam, 300 steps, batch 8, loss on the answer only |
| Learning rate | 2e-5, 30 warmup steps, then cosine decay to 1e-6 |
| Machine | A Mac with Apple silicon, about 6 minutes per seed, with `mlx` 0.33.0, `mlx-lm` 0.32.2 and `transformers` 5.27.1 |

- A new run should reach the scores above within a few points, not identical weights.
- `transformers` 5.27.1 wrongly refuses Kanana's 24 attention heads. The check in `validate_architecture` (`configuration_llama.py`) has to be skipped when `head_dim` is set.

For an NVIDIA GPU, `finetune/train_cuda.py` did the same training with the same data and settings, but with the base model in 4 bits (NF4), so that 4 GB are enough. It used `torch` 2.16.0, `transformers` 5.27.1, `peft` 0.22.0, `bitsandbytes` 0.51.0 and `accelerate` 1.16.0. What it took:

- The Adam of MLX has no bias correction and the one of PyTorch does. `train_cuda.py` undid it, because otherwise the same learning rate trains with steps two to six times smaller.
- `transformers` had to be stopped from downloading and compiling kernels from the Hub.
- All questions start with the same instruction, so each batch read it once. The gradients are the same (checked on two phrases), and without it a batch of 8 does not fit in 4 GB.

## Hybrid: the rules decide, the model verifies

The rules answer, and the model changes the answer only when its share of the probability reaches a cut. The cut is chosen per seed on `finetune/everyday.jsonl`: 471 written schedules, of which 288 remain after dropping those that resemble a case or a training phrase. The base model was in 4 bits (NF4).

Correct, then harmful, as the average of seeds 0, 1 and 2:

| | Real (224) | Realistic (150) | AM or PM (124) |
|---|---:|---:|---:|
| Rules only | **95.5%**, 3.1% | 86.7%, 11.3% | 63.7%, 36.3% |
| Untuned, model always decides (one run) | 81.7%, 14.7% | 82.7%, 12.7% | 68.5%, 26.6% |
| Fine-tuned, model always decides | 91.4%, 4.8% | 89.8%, 6.2% | **86.8%**, 13.2% |
| **Hybrid** | 93.9%, 3.3% | **91.1%**, 7.1% | 84.7%, 15.3% |
| Hybrid, cut chosen without the fakes | 95.1%, 3.1% | 90.7%, 8.0% | 79.8%, 20.2% |

- On real schedules the hybrid repaired none of the mistakes of the rules in any seed, and broke 2, 6 and 3 correct answers.
- The most that any judge of AM, PM and fakes could reach with these rules is 96.4% on `real` (216 of 224), 98.7% on `realistic` and 100% on `ampm`. The other 8 mistakes on `real` needed better rules.
- `everyday.jsonl` has more fakes than real calendars, and they are 22 of the 29 phrases the rules get wrong. That favours a low cut. The last row was planned before the scores were seen.
- These runs used a CPU with AMX, about 6 minutes of training per seed: the same NF4 weights, expanded and computed in bfloat16. 45 of 45 questions got the same answer as in float32. The Mac code of `finetune/train.py` was changed for the hybrid and was never run after that.

After [fixing the rules](#fixing-the-rules), the same adapters were scored again without new training:

| | Real (224) | Realistic (150) | AM or PM (124) |
|---|---:|---:|---:|
| Rules only | **99.6%**, 0.0% | 88.0%, 10.7% | 63.7%, 36.3% |
| Fine-tuned, model always decides | 94.6%, 2.5% | 90.4%, 6.2% | **86.8%**, 13.2% |
| Hybrid | 97.6%, 0.6% | **92.2%**, 6.7% | 84.7%, 15.3% |
| Hybrid, cut chosen without the fakes | 99.0%, 0.1% | 92.0%, 7.3% | 79.8%, 20.2% |

## Fixing the rules

The rules were taught to read ranges where only one end shows that it is a time (`9-2:30`, `2시~4`), bare ranges after a period (`오후 3~6`, `3-5pm`), `반` that starts the next word (`반죽기`), and native hours attached to a word (`방문오후세시`). They skipped a short list of well-known names (`0시축제`).

To check this, an AI that saw neither the rules nor the cases wrote the 240 phrases of `notations.jsonl` for the same kinds of notation, 90 of them without a time. They were scored once, and the rules were not changed afterwards:

| Rules | Correct | Missed | Wrong time |
|---|---:|---:|---:|
| Before | 56.7% | 23.3% | 20.0% |
| After | **96.7%** | 2.5% | 0.8% |

- **Do not read the 99.6% on `real` as better than today's model.** The gaps were listed after looking at the first scores, and at least `0시축제` comes from the `real` cases, so `real` was no longer independent for the rules.
- The phrases contain only the kinds of notation that were being fixed, so this says little about notations nobody has thought of. That is the limit of the rules.
- Known to be missing: ranges that start in the morning and end by the 24-hour clock (`6~14시`).
- What the rules still could not do is AM or PM from the activity, and unknown names that contain a time.

## Prompts and steps, without training

Kanana 1.5 2.1B does the whole job without rules: it writes the time and the text without the time. The weights are in 4 bits (NF4). Correct, then harmful, on the 284 `validation` phrases, of which 24% have no time. A model that always answers "no time" gets those 24%.

| Prompt | `single` | `chain` | `steps2` | `steps4` |
|---|---:|---:|---:|---:|
| Production prompt | 24.6%, 28.5% | - | - | - |
| `short`: the task in one sentence | 15.8%, 29.9% | 23.9%, 0.0% | 32.7%, 19.0% | 23.9%, 1.8% |
| `guide`: with an explanation | 24.3% | 23.9% | 24.3% | 23.9% |
| `shots`: and 12 examples | 51.4%, 27.5% | 62.3%, 23.2% | 54.9%, 39.4% | 57.7%, 28.9% |
| `many`: 40 examples | 60.6%, 31.0% | 66.2%, 17.3% | 60.2%, 35.6% | 65.1%, 26.1% |
| `similar`: 12 examples chosen to resemble the entry | 59.2%, 31.0% | **69.7%, 20.4%** | 61.3%, 35.2% | 69.0%, 25.0% |

- **Prompts:** examples lift the model from 24% to 50–70%. Rewording the explanation after reading its mistakes changed nothing (on 150 phrases, 44.0% → 43.3%, 61.3% → 62.0%, 50.0% → 46.7% and 55.3% → 53.3% for the four workflows).
- **Steps:** writing the four decisions down before the answer is worth 6 to 11 points once there are examples. Splitting them into requests of their own is no better than one answer with four lines, and takes four times the requests.
- Nothing here is usable: every fifth entry would get a wrong time or text.

## Training

LoRA on the same model, with the task name as the whole prompt. The settings are the defaults of `extractor/run.py`: rank 16, `lora_alpha` 32, all 32 layers, AdamW 2e-4, 3 epochs, batch 8, 5% warmup and cosine decay. One run takes about 45 to 75 minutes on a 4-core CPU with AMX and 16 GB, without a GPU.

One run each (seed 0):

| | `single` | `chain` |
|---|---:|---:|
| `validation` (284) | 97.9%, harmful 1.8% | 98.6%, harmful 1.1% |
| `real` (224) | 97.3% | 96.4%, harmful 1.8% |
| `realistic` (150) | 96.0% | 96.0% |
| `ampm` (124) | 90.3% | 94.4% |
| `holdout` (101) | 96.0% | 98.0% |
| `dev` (122) | 97.5% | 99.2% |
| `notations` (240) | 95.0% | 97.9% |
| All scored (961) | 95.5%, harmful 3.9% | 97.0%, harmful 2.6% |

- For comparison on `real`: 97.8% with harmful 2.2% for today's model, whose own results are the starting point of the labels.
- Writing down the steps still helps after training, 918 against 932 of 961 (p = 0.04 with McNemar's test). It is the first sign, not proof, because it is one run each.
- The rules never got past 63.7% on `ampm` and 88.0% on `realistic`.

### Does it read, or repeat?

The same run on the new sets, which did not exist when it was trained (see [README](README.md#is-it-reading-or-repeating-what-it-learned)):

| `chain`, seed 0 | Correct | Harmful |
|---|---:|---:|
| `check` (595) | 97.3% | 2.2% |
| - entries unlike any training phrase (556) | 97.3% | 2.3% |
| - entries with a time (348) | 95.7% | 3.4% |
| - entries without a time (247) | 99.6% | 0.4% |
| `check-variants`: another time (344) | 95.9% | 2.3% |
| `check-variants`: the time removed (344) | 100% | 0.0% |
| `check-variants`: another number in its place (344) | 99.7% | 0.3% |

- It reads. Entries unlike the training phrases score the same as all, a new time is followed even where the activity suggests another, and without the time it does not make one up.
- What is left: AM or PM from the activity (`9시 교대 후`), English `am` and `pm` against the activity (`회식 10am`), and small slips in the remaining text.

### Workflows after training

Each workflow trained once on the same 2,557 phrases (seed 0). Correct, then harmful:

| | `single` | `chain` | `steps2` | `steps4` |
|---|---:|---:|---:|---:|
| Requests per entry | 1 | 1 | 2 | 4 |
| `validation` (284) | 97.9%, 1.8% | 98.6%, 1.1% | 98.9%, 0.7% | 97.9%, 2.1% |
| `check` (595) | 97.1%, 2.2% | **97.3%, 2.2%** | 96.5%, 2.7% | 96.6%, 2.7% |
| `check-variants`, another time (344) | 92.4%, 4.7% | **95.9%, 2.3%** | 89.8%, 7.8% | 90.7%, 7.8% |
| `check-variants`, all (1,032) | 97.4%, 1.6% | **98.5%, 0.9%** | 96.6%, 2.6% | 96.9%, 2.6% |
| `validation-variants`, another time (203) | 92.1%, 5.4% | **93.6%, 3.4%** | 91.1%, 6.9% | 91.6%, 7.4% |
| Wrong half of the day, both sets with another time (547) | 20 | **12** | 36 | 39 |
| Time for the 595 entries of `check`, in batches | 107 s | 166 s | 156 s | 234 s |

- On unchanged entries the four are level: every difference on `validation` and `check` can be chance (p ≥ 0.3).
- With changed times `chain` is the best. Over both sets of variants (1,641 entries) it alone is right 27 times against 12 for `single` (p = 0.02), 43 against 18 for `steps2` and 35 against 13 for `steps4` (both p = 0.002). `check-variants` carries most of this. `validation-variants` points the same way, but would not be enough alone (p ≥ 0.38).
- The gap is the half of the day. In all of these mistakes of `chain`, `steps2` and `steps4` the entry names the half, and the model writes the one that is usual for the activity: 17:00 for `하원 오전 5시`. That is guessing in place of reading, and separate requests do it three times as often. Many of the changed times are absurd (`일출보기 오후 5시반`), so a real calendar has fewer of these mistakes.
- Not tested: more than one seed, and the steps with all 6,050 phrases, which removed the wrong halves of `chain` on `check-variants`.

### As one file on a CPU server

The adapter is added to the base model, and the result is rounded to Q4_K_M with llama.cpp: 1.4 GB. Measured on `check` through `llama-server` on 4 cores of an Intel Xeon at 2.7 GHz, built for AVX2 only, one request at a time:

- 96.8% correct and 2.9% harmful, against 97.3% and 2.2% before rounding. 587 of 595 answers are the same.
- 1.1 s per entry (median), 1.6 s for the slowest 5%, 2.0 s at most.
- 2.4 GB of memory after 40 entries and 4.2 GB after all 595, because the server keeps old prompts. With `--cache-ram 0` it stops growing, see below.
- `llama-server` writes the end token `<|eot_id|>` at the end of the answer. A caller has to remove it.

The [third model](#unusual-hours), measured the same way but with `--cache-ram 0`: 98.5% correct and 1.3% harmful, against 99.0% and 0.8% before rounding. Rounding made three entries wrong and none right. An entry takes 1.2 s (median), 1.8 s for the slowest 5%, 2.5 s at most, and memory never exceeds 2.3 GB over all 595.

### More phrases

`chain`, seed 0, trained on the first 2,557 phrases and on all 5,066:

| | 2,557 | 5,066 |
|---|---:|---:|
| `validation` (284) | 98.6%, 1.1% | 98.6%, 1.1% |
| `check` (595) | 97.3%, 2.2% | **98.0%, 1.5%** |
| - entries with a time (348) | 95.7%, 3.4% | 97.1%, 2.0% |
| - entries unlike any training phrase (556 and 523) | 97.3%, 2.3% | 98.3%, 1.1% |
| `check-variants`, another time (344) | **95.9%, 2.3%** | 93.0%, 6.7% |
| `check-variants`, no time or another number (688) | 99.9%, 0.1% | 100%, 0.0% |

- On `check` the second model alone is right 11 times and the first alone 7 times, on all variants 8 and 17 times. Both can be chance, and it is one seed each.
- The kind of the new mistakes is not chance: all 21 wrong times are the right clock in the wrong half of the day although the entry says it, such as `알바 면접 2am` read as 14:00. `check` alone would not have shown this.
- The reason is in the phrases. Of 5,066, only 6 write 오전, 오후, am or pm next to an hour between 22:00 and 06:00. The activity predicts the written half nearly everywhere, so the model can skip reading it, and more phrases of this kind made the habit stronger.
- The answer is not to add changed times to the training. That would train for the test and end its use as a warning. Instead three writers got the task of describing people for whom such hours are normal: night workers, people who deal with other time zones, and crowded everyday entries.

### Unusual hours

984 phrases more, about 36 other people: night workers, people who live with other time zones, and crowded everyday entries. Phrases that write 오전, 오후, am or pm next to an hour between 22:00 and 06:00 went from 6 to 130. The writers were told what kind of life to describe and never saw a test case or a mistake of the model. All of it is `chain`, seed 0:

| | 2,557 | 5,066 | 6,050 |
|---|---:|---:|---:|
| `validation` (284) | 98.6%, 1.1% | 98.6%, 1.1% | 98.9%, 1.1% |
| `check` (595) | 97.3%, 2.2% | 98.0%, 1.5% | **99.0%, 0.8%** |
| - entries with a time (348) | 95.7%, 3.4% | 97.1%, 2.0% | 98.6%, 1.1% |
| - natural mix (398) | 98.2%, 1.5% | 98.2%, 1.5% | 99.5%, 0.5% |
| - entries unlike any training phrase (556, 523, 518) | 97.3%, 2.3% | 98.3%, 1.1% | 99.0%, 0.8% |
| `check-variants`, another time (344) | 95.9%, 2.3% | 93.0%, 6.7% | **99.4%, 0.6%** |
| `check-variants`, no time or another number (688) | 99.9%, 0.1% | 100%, 0.0% | 100%, 0.0% |
| `validation-variants` (609) | 97.9%, 1.1% | - | 99.7%, 0.0% |

- The half of the day is now read where it is written: 21 mistakes of this kind among the changed times before, none now.
- Against the first model the gain is more than chance on both sets: alone right 11 times against 1 on `check` (p = 0.006), 15 against 2 on the variants (p = 0.002). Against the second model it is on the variants (24 against 2, p < 0.001), but on `check` it could still be chance (9 against 3, p = 0.15).
- What is left on `check`, 6 of 595: the half of the day from the activity (`9시 교대 후`, `조회식 6시`, `야간끝나고 자고 3시에 은행`), one dropped `..`, one missed `알람 13:00 !!!`, and `당직 0900-0900`, where the case expects no time.
- **How far to trust this:** it is one seed, and the mistakes on `check` and its variants decided what the new phrases are about, so these sets are no longer an independent judge. Two more seeds got 98.2% and 97.5% of `check`, so 98.2% on average and not 99.0%: compared with the 98.0% of the second model, that is no gain that can be told from chance. The gain on the changed times holds with every seed: 99.4%, 98.8% and 99.1%. The [final scores](#final-scores) are on sets that played no part in any decision.

### Leave out unsure answers

The model's probability for its whole answer can serve as a limit, below which the schedule stays as the user wrote it. Third model, `validation` and `check` together (879):

| Limit | Correct | Harmful | Missed |
|---|---:|---:|---:|
| none | 99.0% | 0.9% | 0.1% |
| 0.5 | 99.0% | 0.8% | 0.2% |
| 0.7 | 98.6% | 0.6% | 0.8% |
| 0.9 | 97.2% | 0.2% | 2.6% |

It works as intended, but the model is already rarely wrong, so each prevented mistake costs one to several right answers. It stays an option if wrong times turn out to matter more than missed ones.

### Final scores

The setup was frozen before this: `chain`, prompt `label`, all 6,050 phrases, 3 epochs, no limit for unsure answers, and seed 0 as the run that becomes the file for a server. Then `sealed`, `sealed-variants` and `human` were scored for the first time and each once per run. Correct, then harmful:

| | Seed 0 | Seed 1 | Seed 2 | **Average** | 95% interval | Seed 0 as one file (Q4_K_M) |
|---|---:|---:|---:|---:|---:|---:|
| `sealed` (743) | 98.9%, 0.9% | 98.5%, 1.1% | 99.2%, 0.8% | **98.9%, 0.9%** | 97.8–99.4% | 98.9%, 0.8% |
| - natural mix (496) | 99.4%, 0.6% | 99.2%, 0.8% | 99.4%, 0.6% | **99.3%, 0.7%** | 98.1–99.8% | 99.6%, 0.4% |
| - entries with a time (362) | 98.3%, 1.4% | 97.2%, 1.9% | 98.9%, 1.1% | **98.2%, 1.5%** | 96.2–99.1% | 98.1%, 1.4% |
| `sealed-variants` (1,086) | 99.7%, 0.2% | 99.8%, 0.0% | 99.3%, 0.6% | **99.6%, 0.3%** | 99.0–99.8% | 99.8%, 0.0% |
| - another time (362) | 99.2%, 0.6% | 99.4%, 0.0% | 97.8%, 1.9% | 98.8%, 0.8% | 97.1–99.5% | 99.4%, 0.0% |
| `human`, only the time counts (399) | 98.5%, 0.0% | 99.0%, 0.3% | 97.2%, 0.3% | **98.2%, 0.2%** | 96.4–99.1% | 98.7%, 0.0% |
| `real` (224) | 97.3%, 2.2% | 97.3%, 0.9% | 98.7%, 0.4% | **97.8%, 1.2%** | 94.9–99.0% | 97.8%, 1.8% |
| `realistic` (150) | 94.7%, 5.3% | 94.0%, 5.3% | 96.0%, 3.3% | 94.9%, 4.7% | 90.1–97.4% | 96.0%, 4.0% |
| `ampm` (124) | 96.8%, 3.2% | 97.6%, 2.4% | 95.2%, 4.8% | 96.5%, 3.5% | 91.6–98.6% | 96.8%, 3.2% |
| `notations` (240) | 99.2%, 0.4% | 98.8%, 0.8% | 96.7%, 2.5% | 98.2%, 1.2% | 95.6–99.3% | 99.6%, 0.0% |
| `scored`, all with `dev` and `holdout` (961) | | | | 97.3%, 2.2% | 96.0–98.1% | 97.9%, 1.9% |

On `sealed`, `human` and `scored` the file needed 1.3 s per entry (median), 2.2 s for the slowest 5%, 4.3 s at most, and never more than 2.3 GB of memory.

- **Does it only look good?** Not by these sets. A model that repeats what it learned, or a setup tuned to its tests, falls when it meets new ones. `sealed`, by other writers about other people, scores no lower than `check`, on which the choices were made (98.9% and 98.2%). Texts written by people in another style score the same.
- **Compared with today's model** the average is level on `real`, 97.8% each, with fewer harmful results, 1.2% against 2.2%. With 224 entries, a difference of a few points in either direction could hide behind this. Today's model has not been measured on any other set.
- **What it gets wrong:** on `sealed`, 16 of the 21 harmful results of the three runs are the right clock in the wrong half of the day. The weakest group is `realistic`, a third of which looks like a time and is none: 4.7% harmful.
- **What remains uncertain:** apart from `human` and `real`, all sets are written by AI models, like the training phrases. `real` is small and has been scored often. New real schedules would settle it.

### A harder test

The user asked for more accuracy before the backend uses the model. `check` cannot show progress any more: the three runs got 580 to 589 of its 595 entries right. Of the 22 entries that any run got wrong, 15 were wrong in one run only, so chance decides much of what is left.

`hard` was written for this, by two writers who were asked for entries that need a moment of thought and that every Korean would then read the same way. They did not know what the model gets wrong. Two readers labelled each entry. It is an open set: its mistakes may be read. The model of the final scores on it:

| Entries of `hard` | Seed 0 | Seed 1 | Seed 2 | Average |
|---|---:|---:|---:|---:|
| All (624) | 91.7% | 89.7% | 91.5% | **91.0%** |
| About a shift, with a time (155) | 75.5% | 72.9% | 76.8% | **75.1%** |
| Other entries with a time (274) | 96.4% | 93.4% | 95.6% | 95.1% |
| Without a time (195) | 97.9% | 97.9% | 97.4% | 97.8% |

- **The model does not know shifts.** It reads the right clock and picks the wrong half of the day in 95 of its 116 mistakes with shifts: it takes a word for a night shift as a sign of the evening, also when the shift is ending or it is the middle of the night. A duty calendar is where this matters most.
- **The training phrases explain it.** Of the 7,704 that are used, about 230 have a shift and a time without its half of the day, and about 35 of those are in or after a night shift. So 1,311 phrases about the time before, during and after all kinds of shifts were written. The writers got this description of the gap and no entry of the test.
- **No other test showed this.** `check` and `sealed` ask for ordinary months, in which few entries depend on it. The 98.9% of `sealed` still holds for such a mix.

### Average of the runs

The three runs differ only in their seed. Averaging what training changed in the weights gives one model of the same size and speed that depends less on the luck of one run:

| | The three runs | Best run | Average of the weights |
|---|---:|---:|---:|
| `validation` (284) | 98.9%, 99.3%, 99.3% | 99.3% | 99.6% |
| `check` (595) | 99.0%, 98.2%, 97.5% | 99.0% | 99.0% |
| `check-variants` (1,032) | 99.8%, 99.6%, 99.7% | 99.8% | 99.9% |
| `hard` (624) | 91.7%, 89.7%, 91.5% | 91.7% | 91.3% |

It is as good as the best of its runs, without having to know which one that is, but not better in a way that these sets could prove. On `hard` the runs share most mistakes, and there averaging cannot help.

### Phrases about shifts

The model of the final scores was trained on 5,836 phrases. This one saw 9,004: the round about the mistakes left in `check` and the round about shifts came on top. Everything else is the same, seed 0 in both cases:

| | 5,836 phrases | 9,004 phrases | Only the old one right, only the new one right |
|---|---:|---:|---|
| `hard` (624) | 91.7% | **95.7%** | 10, 35 (p < 0.001) |
| - about a shift, with a time (155) | 75.5% | **89.7%** | |
| - other entries with a time (274) | 96.4% | 96.4% | |
| - without a time (195) | 97.9% | 99.5% | |
| `check` (595) | 99.0% | 98.8% | 6, 5 |
| `validation` (284) | 98.9% | 99.3% | 2, 3 |
| `check-variants` (1,032) | 99.8% | 99.8% | 2, 2 |
| `validation-variants` (609) | 99.7% | 100% | 0, 2 |

- **Harmful results on `hard` fell from 48 to 26**, and nothing else got worse in a way that these sets could show.
- **The gain is where the phrases are.** Other entries with a time did not improve, so the round about the mistakes in `check` shows no effect of its own there.
- **This is not an independent score.** No entry of `hard` was shown to a writer and phrases that resemble one are not used, but its mistakes decided what the phrases are about. `sealed-hard` was made to check it: 587 entries by other writers with the same instructions as `hard`, labelled by two readers each. Fixed before anyone scored it: the next model has to get at least 93% right with at most 6% harmful, as the average of 3 runs, and more than the model of the final scores gets. The model for the server is the average of the weights of the 3 runs if it gets at least as many entries of the open sets right as the runs do on average, otherwise seed 0. This is the last round of training.
- **What is left:** 15 of the 27 mistakes are entries about a shift with the right clock in the wrong half of the day (`3직 교대 11시`).

### A larger base model

Is the 2.1B simply too small to know shifts? [Kanana 2 3B](https://huggingface.co/kakaocorp/kanana-2-3b-instruct) is newer and two thirds larger. It saw the same 9,004 phrases in the same workflow, one run with seed 0:

| | Kanana 1.5 2.1B | Kanana 2 3B | Only the 2.1B right, only the 3B right |
|---|---:|---:|---|
| `hard` (624) | 95.7% | 96.0% | 13, 15 (p = 0.85) |
| - about a shift, with a time (155) | 89.7% | 89.0% | |
| - other entries with a time (274) | 96.4% | 97.8% | |
| - without a time (195) | 99.5% | 99.0% | |
| `check` (595) | 98.8% | 98.3% | 8, 5 (p = 0.58) |
| `validation` (284) | 99.3% | 98.6% | 4, 2 (p = 0.69) |
| `check-variants` (1,032) | 99.8% | 99.8% | 2, 2 |
| `validation-variants` (609) | 100% | 99.5% | 3, 0 |

- **The size does not limit the result, the phrases do.** More phrases brought 4 points on `hard`, a larger model none.
- **The 3B costs more:** more memory and time on the server, and its license asks for "Powered by Kanana" on the site. The 2.1B has the Apache 2.0 license.
- **Not a perfect comparison:** the learning rate had to be half as high (1e-4), because the loss jumped from 0.13 to 0.65 at 2e-4 in a first try. No other setting was tried, and it is one run each.
- **Memory:** training it needs up to 14 GB with the standard allocator of Linux and was killed for it. With jemalloc it stays at about 10 to 12 GB at nearly the same speed.

### Final scores of the last model

Three runs on the 9,004 phrases, then the average of their weights. The average got 3,112 of the 3,144 entries of the open sets right, the runs 3,106, 3,106 and 3,094, so by the rule fixed [before](#phrases-about-shifts) it is the model for a server. The sets below played no part in that. Correct, then harmful:

| | Model before, average of 3 runs | Seed 0 | Seed 1 | Seed 2 | **Average of the 3 runs** | Average of the weights | The same as one file (Q4_K_M) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `sealed-hard` (587) | 94.0%, 5.7% | 94.4%, 5.1% | 95.7%, 4.1% | 96.3%, 3.1% | **95.5%, 4.1%** | 96.3%, 3.4% | 96.3%, 3.4% |
| - about a shift, with a time (95) | 87.0% | 93.7% | 92.6% | 93.7% | **93.3%** | 95.8% | 95.8% |
| - other entries with a time (307) | 93.5% | 91.5% | 94.8% | 94.8% | 93.7% | 94.5% | 94.5% |
| - without a time (185) | 98.6% | 99.5% | 98.9% | 100% | 99.5% | 99.5% | 99.5% |
| `sealed` (743) | 98.9%, 0.9% | 98.7%, 1.1% | 98.7%, 1.2% | 99.1%, 0.8% | **98.8%, 1.0%** | 98.9%, 0.8% | 98.9%, 0.8% |
| `sealed-variants` (1,086) | 99.6%, 0.3% | 99.9%, 0.1% | 99.9%, 0.1% | 99.9%, 0.0% | **99.9%, 0.1%** | 99.9%, 0.0% | 100%, 0.0% |
| `human`, only the time counts (399) | 98.2%, 0.2% | 99.2%, 0.0% | 98.2%, 0.3% | 97.5%, 0.5% | **98.3%, 0.3%** | 99.0%, 0.0% | 99.2%, 0.0% |
| `real` (224) | 97.8%, 1.2% | 95.1%, 4.0% | 97.3%, 1.8% | 97.3%, 1.3% | **96.6%, 2.4%** | 97.3%, 1.8% | 97.8%, 0.9% |
| `realistic` (150) | 94.9%, 4.7% | 92.7%, 6.7% | 95.3%, 4.7% | 94.7%, 4.7% | 94.2%, 5.3% | 94.0%, 5.3% | 94.0%, 5.3% |
| `ampm` (124) | 96.5%, 3.5% | 96.8%, 3.2% | 96.8%, 3.2% | 96.8%, 3.2% | 96.8%, 3.2% | 96.8%, 3.2% | 96.8%, 3.2% |
| `notations` (240) | 98.2%, 1.2% | 98.3%, 1.2% | 97.9%, 1.2% | 98.8%, 1.2% | 98.3%, 1.2% | 99.6%, 0.4% | 99.6%, 0.4% |
| `scored`, all with `dev` and `holdout` (961) | 97.3%, 2.2% | 96.4%, 3.2% | 97.3%, 2.3% | 97.1%, 2.1% | 96.9%, 2.5% | 97.5%, 2.2% | 97.6%, 2.0% |

Over all 3,771 requests of these sets, one at a time on 4 cores, the file needed 1.0 s per entry (median), 1.9 s for the slowest 5%, 3.4 s at most, and never more than 2.4 GB of memory.

- **The phrases about shifts help, and an independent set confirms it.** On `sealed-hard`, 41 entries got better and 25 worse over the three runs (p = 0.04), about shifts 21 and 6 (p = 0.03). The p-values come from swapping old and new per entry.
- **The open set promised more than it held.** `hard` gained 4.6 points over three runs, `sealed-hard` 1.4. Part of that is the test: fewer of its entries are about shifts, and the model before was already better at them there (87.0% against 75.1%). The other entries with a time gained nothing on `sealed-hard`.
- **Ordinary entries are as good as before, not better.** `sealed` and `human` did not move.
- **`real` went down for the runs, from 97.8% to 96.6%.** 6 entries got better and 11 worse, which chance does in one of six cases (p = 0.17). But the clock in the wrong half of the day went from 1 result in three runs to 10, most of them in seed 0, so the phrases about shifts may have a small price on ordinary entries. The average of the weights has 218 of 224 right and the file 219. Seed 0 of the model before had 218 and 219.
- **Compared with today's model** the file is about level on `real`: 97.8% correct and 0.9% harmful against 97.8% and 2.2%. Today's model has not been measured on any other set.
- **What would still help** is not another round of written phrases but real schedules: `real` is small, has been scored often, and holds hardly any shifts.

### Four approaches side by side

The user asked for another round, with several cloud machines that each try another approach at the same time. This plan was written before any of them was trained.

Everything is like the last model (9,004 phrases, `chain`, 3 epochs, rank 16, no dropout) except for one thing each:

| Approach | What changes | Why it could help |
|---|---|---|
| More phrases | 1,227 new ones, about what is still wrong on `hard`, `check` and `validation`: the half of the day in unusual situations, numbers that look like a time, and what belongs to the time | Only phrases have ever helped a trained model |
| Fewer rounds | 2 epochs instead of 3 | The loss ends near zero, so the model knows its phrases by heart. Less of that could leave more of what it knew before |
| More room | LoRA rank 64 instead of 16 | What training may change could be too little to hold everything |
| Forgetting on purpose | Dropout 0.1 in the LoRA layers | Another way against learning by heart, at full length |

How they are compared:

- **A new test decides,** `unseen`: difficult entries by three writers about 45 other people, labelled by two readers each. The mistakes in `hard` and `check` say what the new phrases are about, so these two favour the first approach and only support the decision. Nobody reads the mistakes in `unseen` before the round is over, and nobody chooses by `sealed`, `sealed-hard`, `human` or `scored`.
- **Two runs each,** seeds 0 and 1, against the same seeds of the last model. Another seed alone changed `hard` by up to 2 points, so one run cannot tell the approaches apart.
- **An approach wins** if it has the most right answers on `unseen`, at least 1 point more than the last model on average, not more harmful ones, and loses at most half a point on `check`. If none does, the last model stays.
- **The winner has to prove it** with a third seed and then on the sealed sets. With four tries, one of them looks good by chance more easily than a single one.

**None of them won, so the last model stays.** Correct (seed 0, seed 1), then harmful:

| | `unseen` (813) | `hard` (624) | `check` (595) | `validation` (284) |
|---|---:|---:|---:|---:|
| **Last model** | **96.8%** (96.9, 96.7), 2.9% | 95.9% (95.7, 96.2), 4.0% | 99.1% (98.8, 99.3), 0.8% | 99.1% (99.3, 98.9), 0.7% |
| Dropout 0.1 | 96.0% (96.3, 95.7), 3.6% | 95.3% (95.4, 95.2), 4.4% | 98.4% (98.2, 98.7), 1.3% | 99.1% (98.9, 99.3), 0.9% |
| More phrases | 95.9% (96.6, 95.2), 3.8% | 96.6% (97.3, 95.8), 3.2% | 98.8% (99.0, 98.7), 1.1% | 99.3% (99.3, 99.3), 0.7% |
| 2 epochs | 95.0% (95.4, 94.5), 4.5% | 95.2% (95.0, 95.4), 4.6% | 98.3% (98.3, 98.3), 1.2% | 98.6% (98.6, 98.6), 1.1% |
| Rank 64 | 93.4% (94.7, 92.1), 5.3% | 92.8% (92.5, 93.1), 6.2% | 96.8% (96.8, 96.8), 1.8% | 97.4% (98.2, 96.5), 1.2% |

Against the same seeds of the last model on `unseen`, results of both runs together:

| | Difference | Better, worse | Chance | A shift, with a time (100) | Another entry with a time (421) | No time (292) |
|---|---:|---:|---:|---:|---:|---:|
| Last model | - | - | - | 94.5% | 96.4% | 98.1% |
| Dropout 0.1 | -0.8 | 16, 29 | p = 0.08 | 93.5% | 95.4% | 97.8% |
| More phrases | -0.9 | 22, 37 | p = 0.07 | 96.5% | 95.8% | 95.7% |
| 2 epochs | -1.8 | 15, 45 | p < 0.01 | 92.0% | 95.2% | 95.5% |
| Rank 64 | -3.4 | 21, 76 | p < 0.01 | 89.0% | 92.0% | 96.9% |

The mistakes on `unseen`, per run:

| | Wrong time | Wrong text | Time missed |
|---|---:|---:|---:|
| Last model | 19 | 4.5 | 2.5 |
| Dropout 0.1 | 21 | 8 | 3.5 |
| More phrases | 23.5 | 7 | 3 |
| 2 epochs | 30 | 6.5 | 4.5 |
| Rank 64 | 32.5 | 10.5 | 10.5 |

- **More phrases help only where they came from.** On `hard`, whose mistakes they were written about, the model gained 0.6 points (p = 0.37); on `unseen` it lost 0.9. Entries about shifts went up on both, by 3.2 and 2.0 points, within chance. Entries without a time went down from 98.1% to 95.7% on `unseen` (p < 0.01, but found by looking at three kinds of entries for four approaches). Judged by `hard` alone, and after its first run (97.3%), this approach would have been taken.
- **Learning by heart does not seem to be the problem.** 2 epochs and dropout both work against it, and neither gained anything.
- **More room is worse,** on every set, also on the easier ones: `check` went from 99.1% to 96.8%. The learning rate stayed the same; whether a lower one would suit the larger adapter was not tried.
- **No approach has mistakes of its own kind.** All four have more of each kind than the last model. 8 entries of `unseen` are wrong in all ten runs, so no way of training reached them.
- **How sure this is.** Seeds 0 and 1 are the two better runs of the last model on `unseen`; seed 2 has 96.1%, the average of all three is 96.6%. So dropout and more phrases may be as good as the last model, but nothing suggests that they are better. 2 epochs and rank 64 are worse beyond chance.
- **Not done:** no third seeds and no sealed set, because nothing had to be confirmed. The mistakes in `unseen` are still unread.
- **The 1,227 phrases are not in `phrases.jsonl` any more,** so that training it again gives the last model. They are in commit `7fd9d61`.

## All scores of the removed approaches

Correct, then harmful. `RESULTS.md` used to show these scores, rounded, for everything without "average of 3 runs". The results per category and the counts of altered and invalid answers are in `results.json` of commit `369a984`, and those of the rules before the fix in commit `b1ce5cc`.

| Approach | Real (224) | Realistic (150) | AM or PM (124) | `holdout` (101) | `dev` (122) |
|---|---:|---:|---:|---:|---:|
| **Gemma 4 31B via Gemini API (in use today)**, for comparison | **97.8%**, 2.2% | - | - | - | - |
| Rules only, after the fix | 99.6%, 0.0% (not independent) | 88.0%, 10.7% | 63.7%, 36.3% | 100%, 0.0% | 100%, 0.0% |
| Fixed rules decide, fine-tuned Kanana 1.5 2.1B in 4 bits verifies (average of 3 runs) | 97.6%, 0.6% (not independent) | 92.2%, 6.7% | 84.7%, 15.3% | - | - |
| Rules only, before the fix | 95.5%, 3.1% | 86.7%, 11.3% | 63.7%, 36.3% | 100%, 0.0% | 100%, 0.0% |
| Rules + Gemma 4 E4B decides AM or PM | 95.5%, 3.1% | 87.3%, 10.7% | 62.9%, 37.1% | - | - |
| Rules + Gemma 4 E2B decides AM or PM | 94.6%, 4.0% | 86.0%, 11.3% | 62.9%, 37.1% | 98.0%, 1.0% | 95.9%, 3.3% |
| Rules + KLUE-RoBERTa base rejects fakes (average of 3 runs) | 94.5%, 2.8% | 93.1%, 6.0% | - | - | - |
| Rules decide, fine-tuned Kanana 1.5 2.1B in 4 bits verifies (average of 3 runs) | 93.9%, 3.3% | 91.1%, 7.1% | 84.7%, 15.3% | - | - |
| Rules + fine-tuned Kanana 1.5 2.1B, not quantized, decides AM or PM and rejects fakes (average of 3 runs) | 93.3%, 3.1% | 91.1%, 5.6% | 88.4%, 11.6% | - | - |
| Rules + Kanana 1.5 2.1B decides AM or PM | 91.1%, 7.6% | 83.3%, 14.0% | 62.1%, 37.9% | 97.0%, 3.0% | 95.1%, 4.9% |
| Rules + Qwen3.5 4B decides AM or PM | 87.5%, 11.2% | 83.3%, 14.0% | 54.8%, 45.2% | - | - |
| Rules + Ministral 3 3B decides AM or PM | 64.7%, 33.0% | 78.7%, 18.0% | 50.0%, 50.0% | - | - |
| Rules + Granite 4.2 3B decides AM or PM | 64.7%, 33.0% | 78.0%, 18.7% | 50.8%, 49.2% | - | - |
| Kanana 1.5 2.1B only finds the time | - | - | - | 73.3%, 5.0% | 70.5%, 4.9% |
| Qwen3.5 2B only finds the time | - | - | - | 62.4%, 8.9% | 75.4%, 6.6% |

Except for the two rows that say so, everything was scored with the rules before the fix.

Size and speed when the model only decides AM or PM, measured in Ollama on a machine with an Intel Core i7-10750H:

| Model | Parameters | Quantization | Download | Memory when loaded | Per call |
|---|---:|---|---:|---:|---:|
| Gemma 4 E2B | 4.6B | Q4_K_M | 4.6 GB | 0.3 GB | 0.67 s |
| Kanana 1.5 2.1B | 2.32B | Q4_K_M | 1.5 GB | 2.3 GB | 0.13 s |

The 0.3 GB is what Ollama reported. It looks too low for a model of that size and was not checked.
