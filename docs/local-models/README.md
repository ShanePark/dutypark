# Local models

Tests and experiments for running Dutypark's AI features on small local models instead of an external API.

The first and so far only job is **schedule time**: can a local model replace `gemma-4-31b-it`, called through the Gemini API, in `ScheduleTimeParsingService`? It has to find the time in a short Korean schedule text and remove it from the text: `치과 3시` becomes `치과` at 15:00.

This directory holds the test cases, the scoring tool, the experiments so far and the plan. If you take over the work, read [Status](#status) first. [History](#history) lists the steps and decisions. The latest scores are in [RESULTS.md](RESULTS.md).

| File | Purpose |
|---|---|
| `benchmark.py` | Asks a model, scores the answers, writes `results.json` and `RESULTS.md` |
| `rules.py` | Finds, computes and removes times without a model |
| `cases.jsonl`, `real_cases.jsonl` | Test cases |
| `notations.jsonl` | 240 phrases that checked the changed rules, see [Fixing the rules](#fixing-the-rules). Not part of the benchmark |
| `classifier/` | Fine-tuning experiment with small encoders: `train.py` and its own training phrases |
| `finetune/` | Fine-tuning experiment with a small text model: `phrases.py` writes `ampm.jsonl`, `train.py` trains and scores (`train_cuda.py` on an NVIDIA GPU), `everyday.jsonl` has the ordinary schedules that set the cut |
| `test_benchmark.py` | Tests of the cases, the scoring and the rules |

Nothing here is used by the backend yet.

## Status

As of 2026-12-24, scored on the 224 real schedules:

| Approach | Correct | Harmful |
|---|---:|---:|
| **Gemma 4 31B via Gemini API (in use today)** | **97.8%** | **2.2%** |
| **Rules only, no model, after [fixing their gaps](#fixing-the-rules)** | 99.6% (not independent) | 0.0% |
| **Fixed rules decide, fine-tuned Kanana 1.5 2.1B in 4 bits verifies (average of 3 runs)** | 97.6% (not independent) | 0.6% |
| Rules only, no model, before | 95.5% | 3.1% |
| Rules + Gemma 4 E4B decides AM or PM | 95.5% | 3.1% |
| Rules + Gemma 4 E2B decides AM or PM | 94.6% | 4.0% |
| Rules + Kanana 1.5 2.1B decides AM or PM | 91.1% | 7.6% |
| Rules + KLUE-RoBERTa base rejects fakes (average of 3 runs) | 94.5% | 2.8% |
| **Rules + fine-tuned Kanana 1.5 2.1B decides AM or PM and rejects fakes (average of 3 runs)** | 93.3% | 3.1% |
| Rules decide, fine-tuned Kanana 1.5 2.1B in 4 bits verifies (average of 3 runs) | 93.9% | 3.3% |

- **Finding the time and removing it does not need a model.** Rules do it better than every local model tried, and run instantly.
- **AM or PM needs fine-tuning.** When only the activity tells (`동창 모임 7시`), the rules are right in 64% of 124 cases and no untuned model does clearly better. The [fine-tuned Kanana](#fine-tuned-text-model) reaches 88%, but is not yet better than the rules on real schedules. The model in use today has not been measured on these cases.
- **A fine-tuned classifier rejects fake times well** in written phrases, but real schedules hardly contain any. There it drops a few real times instead, so the score falls slightly.
- All rows with a model except the hybrid used the rules before the fix.
- **Do not read 99.6% as better than Gemma.** The gaps were listed after looking at the first scores, and at least `0시축제` comes from the `real` cases, so `real` is no longer independent for `rules`. New real schedules are needed.
- **What the rules still cannot do is AM or PM from the activity** and unknown names that contain a time. That is the job left for a model. See [the hybrid](#hybrid-the-rules-decide-the-model-verifies).
- Nothing has been changed in the backend.

## Set up on another machine

`benchmark.py` needs Python 3.12 or later and [Ollama](https://ollama.com), and no Python packages.

```bash
cd docs/local-models
python3 -m unittest                              # no model needed
python3 benchmark.py rules                       # baseline, no model needed
ollama pull qwen3.5:4b
python3 benchmark.py qwen3.5:4b --strategy ampm
```

- `--quick` prints a rough score from 30 `dev` cases without saving it. Use it to pick the models worth a full run.
- `--split real ampm` scores only those cases, `--failures dev` prints the failed ones with the model's answers.
- `--cpu-speed` also measures speed and RAM without a GPU. Keep the machine idle, and set `OLLAMA_NUM_PARALLEL=1`, because memory grows with parallel requests and the backend sends one at a time.
- `--url` and `--hardware` select an Ollama server on another machine and name that machine in the report.
- `--openai-url` scores a model behind an API, for example the one in production. It sends only the texts of the case files:

  ```bash
  GEMINI_API_KEY=... python3 benchmark.py gemma-4-31b-it --strategy generate \
    --openai-url https://generativelanguage.googleapis.com/v1beta/openai
  ```

Commit `results.json` and `RESULTS.md` after a run. Model answers are cached in `build/local-models/`, which is not in git, so an interrupted run continues where it stopped. Delete a model's files there after pulling a new version under the same name.

The classifier needs `torch` and `transformers` in a virtual environment, and is practical only on a GPU (4 GB is enough, about two minutes per seed). Keep the weights out of git:

```bash
python3 classifier/train.py --base klue/roberta-base --seeds 0 1 2
```

## Strategies

| In the tables | `--strategy` | What the model does | What code does |
|---|---|---|---|
| Model does everything | `generate` | Returns the times and the new text, with the prompt read from `ScheduleTimeParsingService.kt` | Validates the answer like `ScheduleTimeParsingWorker` |
| Model only finds the time | `extract` | Copies the part of the text that is the time | Computes the time and removes that part |
| Model only decides AM or PM | `ampm` | Says 오전 or 오후, only when the hour is bare (`7시`) | Everything else |
| Rules only, no model | `rules` | Nothing | Everything; a bare 1–6시 is PM and 7–11시 AM, apart from a short list of activities |

## Cases

| Split | Cases | Content | Use |
|---|---:|---|---|
| `real` | 224 | Anonymised schedules from the live service | Scoring only. The best guess of what users would see, but no longer independent for `rules` |
| `realistic` | 150 | Written phrases, a third of them with a number or title that looks like a time | Scoring only. Shows how well fakes are rejected |
| `ampm` | 124 | A bare hour where the activity decides between AM and PM | Scoring only |
| `holdout` | 101 | Many notations | Scoring only. The rules have been changed since it was written, so it is no longer independent for `rules` |
| `dev` | 122 | Many notations | Tuning prompts and rules |

Rules that keep the scores honest:

- Tune only on `dev` or on new phrases. Do not read failures of the other splits while tuning, and do not add phrases from them to a prompt, a rule or the training data. `train.py` drops training phrases that resemble a case, and a test checks the prompts.
- Write phrases that people would really put on a calendar. Contrived look-alikes made earlier scores meaningless.
- An accepted text only deletes from the original. When people would disagree about a time, accept both readings or leave the case out.
- `real_cases.jsonl`: names, places, dates and times were replaced with invented ones that keep the notation, spacing and typos; the answers were changed with them and corrected by hand. This repository is public, so anonymise new entries the same way and leave out anything sensitive that a friend of the user could still recognise. Entries without a time are the ones most likely to be mistaken for one, not a random sample.

`times` lists the accepted `[start, end]` pairs and `contents` the accepted texts. Both are `null` when the schedule must stay unchanged.

## Scores

`RESULTS.md` shows, for each group of cases, the share of correct and of **harmful** results: a wrong time or a wrong text that the user would see. A missed time is not harmful, because the schedule stays as the user wrote it. With 100 to 220 cases per group, differences of less than about 10 points can be chance.

The row "gemma-4-31b-it, stored results" is the comparison with today's model. It counts what production had stored for the original entries behind the `real` cases, so it exists only for that group. It is not perfect either: it got 5 of 224 wrong, for example it left `까지` or `쯤` in the text, read `4:30` as 04:30 and took the name `0시축제` for midnight. The score flatters it, because the expected answers started from its own results and were corrected only where a second look found a mistake. To measure it on the other groups, use `--openai-url` as shown above.

`results.json` also has the results per category, **altered** answers (characters that deleting parts of the original cannot produce) and **invalid** ones (unreadable). Memory without a GPU is the resident memory of the model process. Seconds are the median for one call at a time with the model loaded and the prompt cached.

## What was tried

All models ran in Ollama with a Q4 quantization, except the Qwen 0.8B and 2B (Q8).

### Models

Share of 30 texts each model got right, asked in two ways. With so few texts, one text is 3 points, so only large gaps matter.

- **Model does everything** (`generate`): the model returns the time and the text without it, like production today.
- **Model only finds the time** (`extract`): the model copies the part that is the time, and code computes it and removes it.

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

### Prompt tuning: is this a real time?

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

### One prompt or one per question

One prompt that asks for the times and the remaining text together, against four separate prompts: is there a time, which one, AM or PM, and what is left. Both used the same rules and the same examples. Correct answers, 40 texts per group:

| Texts | Gemma 4 E2B, all at once | Gemma 4 E2B, one by one | Kanana 1.5 2.1B, all at once | Kanana 1.5 2.1B, one by one |
|---|---:|---:|---:|---:|
| Real, with a time | 60.0% | 67.5% | 82.5% | 12.5% |
| Real, without a time | 97.5% | 90.0% | 70.0% | 90.0% |
| Realistic, with fakes | 57.5% | 60.0% | 70.0% | 40.0% |
| AM or PM from the activity | 50.0% | 60.0% | 72.5% | 25.0% |

- Splitting is not a general win. Gemma read the clock time better, but damaged the remaining text more often. Kanana got much worse at everything except saying that there is no time.
- Both stay below the rules, so the script was not kept. Qwen3.5 4B was not measured.

### AM or PM

The rules find and remove the time, and the model answers only 오전 or 오후 for a bare hour. Correct on the 124 `ampm` cases:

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

This is one untuned prompt, which also states the default hours. Models may lean on that default too much.

### Fine-tuned classifier

Small pretrained encoders, which only classify text, were fine-tuned for the same question as above: is this a real time? The rules do the rest. Each base was trained three times with different seeds, on about 1,200 candidates. The runs differ only in the random seed.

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

- KLUE-RoBERTa base also did best, by a small margin, on the 91 phrases of the prompt tuning, which are in another style. It is the default of `train.py`. KoELECTRA base did worst there, because it had learned the style of the training phrases.
- "Fakes rejected" varies so much because of the cut, the probability from which a time counts as real. It is set per run so that 99% of the 207 real times stay, which means that the three hardest real times decide it. For KLUE-RoBERTa base it came out at 0.03, 0.09 and 0.50, and the run with 0.03 let many fakes through. With a fixed cut of 0.50 the three runs reject 87.8–95.1%, but keep only 96.6–99.0% of the real times. There are also only 41 fakes, so each one is 2.4 points.
- The seeds differ by up to 7 points, so compare averages of several seeds, never single runs.
- Training phrases and `realistic` cases were written by the same kind of AI from similar lists of ideas. Close matches were removed, but expect a lower gain on new phrases. Fakes are also rare in real schedules: `0시축제` was the only clear one.
- Training took about 80 s per seed on a 4 GB GPU. On a CPU it was too slow to be practical. Using the trained model on a CPU has not been measured.

**Real schedules**, on the 224 `real` cases. There is almost nothing to reject, so the classifier does not help here and drops a few real times:

| Approach | Correct, run 1 | Run 2 | Run 3 | **Average** | Harmful, run 1 | Run 2 | Run 3 | **Average** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Gemma 4 31B via Gemini API (in use today)** | - | - | - | **97.8%** | - | - | - | **2.2%** |
| Rules only | - | - | - | **95.5%** | - | - | - | **3.1%** |
| KLUE-RoBERTa base | 95.1% | 95.1% | 93.3% | **94.5%** | 3.1% | 2.7% | 2.7% | **2.8%** |
| KoELECTRA small | 95.5% | 95.1% | 95.1% | **95.2%** | 3.1% | 3.1% | 3.1% | **3.1%** |
| mmBERT small | 95.5% | 95.5% | 94.6% | **95.2%** | 3.1% | 3.6% | 3.6% | **3.4%** |

`train.py` is a tidied version of the script behind these numbers. It also drops training phrases that resemble the newer cases, so expect slightly different results. It was checked with one run of KoELECTRA small (seed 0): 88.7% on `realistic` and 95.5% on `real`.

### Fine-tuned text model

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

To repeat it, run this on a Mac with Apple silicon. The settings are the defaults of `train.py`:

```bash
python3.13 -m venv .venv && .venv/bin/pip install mlx==0.33.0 mlx-lm==0.32.2 transformers==5.27.1
.venv/bin/python finetune/train.py --untuned
.venv/bin/python finetune/train.py --seeds 0 1 2   # about 6 minutes per seed
```

| | |
|---|---|
| Base model | `kakaocorp/kanana-1.5-2.1b-instruct-2505`, revision `7df4bc3`, not quantized |
| Data | `finetune/ampm.jsonl` and parts of `classifier/training.jsonl`: 1,163 questions to train, 175 to validate |
| LoRA | rank 8, scale 10 (`lora_alpha` 80 in PEFT), no dropout, all linear layers of the last 16 blocks |
| Training | Adam, 300 steps, batch 8, loss on the answer only |
| Learning rate | 2e-5, 30 warmup steps, then cosine decay to 1e-6 |

- Expect the scores above within a few points, not identical weights.
- `transformers` 5.27.1 wrongly refuses Kanana's 24 attention heads. Skip the check in `validate_architecture` (`configuration_llama.py`) when `head_dim` is set.

On an NVIDIA GPU, `train.py` uses `train_cuda.py`: the same data and settings, but the base model is in 4 bits (NF4), so that 4 GB are enough. Keep the environment and the weights in `build/local-models/`, which is not in git:

```bash
python3 -m venv ../../build/local-models/venv
../../build/local-models/venv/bin/pip install torch==2.16.0 transformers==5.27.1 peft==0.22.0 bitsandbytes==0.51.0 accelerate==1.16.0
../../build/local-models/venv/bin/hf download kakaocorp/kanana-1.5-2.1b-instruct-2505 --revision 7df4bc35ccd610e451809d7106e1c3cf82bfd44c --local-dir ../../build/local-models/kanana-1.5-2.1b
../../build/local-models/venv/bin/python finetune/train.py --base ../../build/local-models/kanana-1.5-2.1b
```

- The Adam of MLX has no bias correction and the one of PyTorch does. `train_cuda.py` undoes it, because otherwise the same learning rate trains with steps two to six times smaller.
- `train_cuda.py` skips the check of the attention heads itself, and stops `transformers` from downloading and compiling kernels from the Hub.
- All questions start with the same instruction, so each batch reads it once. The gradients are the same (checked on two phrases), and without it a batch of 8 does not fit in 4 GB.

### Hybrid: the rules decide, the model verifies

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
- The most that any judge of AM, PM and fakes could reach with these rules is 96.4% on `real` (216 of 224), 98.7% on `realistic` and 100% on `ampm`. The other 8 mistakes on `real` need better rules.
- `everyday.jsonl` has more fakes than real calendars, and they are 22 of the 29 phrases the rules get wrong. That favours a low cut. The last row was planned before the scores were seen.
- These runs used a CPU with AMX, about 6 minutes of training per seed: the same NF4 weights, expanded and computed in bfloat16. 45 of 45 questions got the same answer as in float32. The Mac code of `train.py` was changed for the hybrid and has not been run since.

After [fixing the rules](#fixing-the-rules), the same adapters were scored again without new training:

| | Real (224) | Realistic (150) | AM or PM (124) |
|---|---:|---:|---:|
| Rules only | **99.6%**, 0.0% | 88.0%, 10.7% | 63.7%, 36.3% |
| Fine-tuned, model always decides | 94.6%, 2.5% | 90.4%, 6.2% | **86.8%**, 13.2% |
| Hybrid | 97.6%, 0.6% | **92.2%**, 6.7% | 84.7%, 15.3% |
| Hybrid, cut chosen without the fakes | 99.0%, 0.1% | 92.0%, 7.3% | 79.8%, 20.2% |

### Fixing the rules

The rules now read ranges where only one end shows that it is a time (`9-2:30`, `2시~4`), bare ranges after a period (`오후 3~6`, `3-5pm`), `반` that starts the next word (`반죽기`), and native hours attached to a word (`방문오후세시`). They skip a short list of well-known names (`0시축제`).

To check this, an AI that saw neither the rules nor the cases wrote the 240 phrases of `notations.jsonl` for the same kinds of notation, a third of them without a time. They were scored once, and the rules were not changed afterwards:

| Rules | Correct | Missed | Wrong time |
|---|---:|---:|---:|
| Before | 56.7% | 23.3% | 20.0% |
| After | **96.7%** | 2.5% | 0.8% |

- The phrases contain only the kinds of notation that were being fixed, so this says little about notations nobody has thought of. That is the limit of the rules.
- Known to be missing: ranges that start in the morning and end by the 24-hour clock (`6~14시`).

### Speed on a small server

Measured on a low-spec server without a GPU, one call at a time:

| Model | Memory | Model does everything | Model only finds the time |
|---|---:|---:|---:|
| Kanana 1.5 2.1B | 2.1 GB | 4–10 s | 1–3 s |
| Qwen3.5 2B | 2.9 GB | about 19 s | about 6 s |
| Qwen3.5 4B | 3.7 GB | 35–42 s | 12–15 s |

Parsing runs in the background, so a few seconds are fine. The backend gives up after 120 s. Gemma 4 E2B has not been measured there.

## History

Why each step was taken. Add new steps at the end.

| Date | Step | Result | Decision |
|---|---|---|---|
| until 2026-12-23 | 12 small models do everything, or only find the time | Worst at rewriting the text | Leave computing and removing the time to code |
| | Rules without a model | 95.5% on real schedules | Use a model only for what rules cannot judge |
| | Prompts and encoders against fake times | Encoders help on written phrases, not on real schedules | Not adopted |
| 2026-12-23 | Gemma 4 31B on a 24 GB Mac | 20.4 GB, too large for its GPU | Use today's model only as the reference |
| | Gemma 4 E4B, Qwen3.5 4B, Granite 4.2 3B and Ministral 3 3B decide AM or PM | None beats the rules | Fine-tune a small text model |
| 2026-12-24 | Fine-tune Kanana 1.5 2.1B | 88% on AM or PM, 2 points below the rules on real schedules | Promising; paused before the 4-bit check, whose conversion failed |
| | The rules decide, Kanana in 4 bits verifies | Better on written phrases, 1.6 points below the rules on real schedules, where it repairs nothing | Fix the rules first, then decide about the model |
| | Fix the known gaps of the rules | 99.6% on real schedules, 96.7% on new phrases of the same kinds | Only AM or PM and unknown names are left for a model |

## Next steps

1. **Decide who extracts the time:** the rules with the fine-tuned model as a check, or a small model fine-tuned to do the whole job, which has not been tried.
2. **Get independent numbers:** new real schedules, and `gemma-4-31b-it` on `realistic` and `ampm`, which shows whether the model matches it where the rules are weak.
3. **Decide about the classifier.** It is worth its extra service only if fakes turn out to be common. Before that, enlarge the validation set to steady the cut and test on phrases written by people.
4. **Measure speed and memory** of the chosen approach on the target server without a GPU.
5. **Move the winner to the backend** behind the current service, and keep the Gemini API as the fallback until the results agree.

When choosing models: test the newest generation of a family at each size, skip a model whose successor exists, use Q4 for about 4B parameters, and check the license. EXAONE, HyperCLOVA X and LFM have their own terms. On Hugging Face, KoELECTRA base is Apache-2.0 and mmBERT MIT, but the pages of KoELECTRA small and KLUE-RoBERTa name no license, so check their original repositories before adopting one.
