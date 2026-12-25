# Local models

Tests and experiments for running Dutypark's AI features on small local models instead of an external API.

The first and so far only job is **schedule time**: can a local model replace `gemma-4-31b-it`, called through the Gemini API, in `ScheduleTimeParsingService`? It has to find the time in a short Korean schedule text and remove it from the text: `치과 3시` becomes `치과` at 15:00.

This directory holds the test cases, the scoring tool and the current approach. If you take over the work, read [Status](#status) first. [HISTORY.md](HISTORY.md) records everything that was tried, with the effect and the decision of each step. The latest scores of the benchmark are in [RESULTS.md](RESULTS.md).

| File | Purpose |
|---|---|
| `benchmark.py` | Asks a model, scores the answers, writes `results.json` and `RESULTS.md` |
| `cases.jsonl`, `real_cases.jsonl` | Test cases of the benchmark |
| `notations.jsonl` | 240 more scored phrases, used by `extractor/` |
| `extractor/` | The current approach, a small text model that does the whole job: `phrases.jsonl` has its training phrases, the other `.jsonl` files its tests, `workflows.py` the prompts and requests, `run.py` asks, trains and compares. See [The extractor](#the-extractor) |
| `test_benchmark.py` | Tests of the cases, the scoring, the report and `extractor/` |
| `HISTORY.md` | What was tried, in the order it happened |

Nothing here is used by the backend yet.

## Status

Ready to be tried in the backend, 2026-12-26. A small model, Kanana 1.5 2.1B, trained on 9,004 written phrases, does the whole job without any rule. The file for a server is the average of three training runs, rounded to 4 bits. On the 224 real schedules it gets 97.8% right and 0.9% harmful, today's model 97.8% and 2.2%. The setup: workflow `chain`, prompt `label`, all phrases, 3 epochs. [HISTORY.md](HISTORY.md#final-scores-of-the-last-model) has all scores and how it got there. No more training is planned.

It had to pass all of this. The limits were set before the sets were scored:

| Check | Limit | Average of the 3 runs | The file |
|---|---|---|---|
| `sealed` | at least 97% correct, at most 2% harmful | 98.8%, 1.0% | 98.9%, 0.8% |
| `sealed`, every entry with a time | at least 95% correct | 98.2% | 98.1% |
| `sealed-hard` | at least 93% correct, at most 6% harmful, and more than the model before (94.0%) | 95.5%, 4.1% | 96.3%, 3.4% |
| `human`, only the time counts | at least 95% correct | 98.3% | 99.2% |
| `sealed-variants` | at least 97% correct | 99.9% | 100% |
| As one file on a CPU server | within 1 point of the same model before rounding, under 10 s per schedule and 3 GB of memory | | at most 0.4 points away; 1.0 s, at most 3.4 s; 2.4 GB |

**Known weak spots:** the half of the day, when the entry does not say it and the activity is unusual (`조회식 6시`) or a shift whose hours differ from place to place (`3직 교대 11시`); bare ranges (`13-22`); and numbers that look like a time: on `realistic` 5.3% of the results are harmful. On `real`, the three runs average 96.6%, a little less than the 97.8% of the model before. That can be chance, see [HISTORY.md](HISTORY.md#final-scores-of-the-last-model).

**The trained weights are not in git.** Their place is the release `schedule-time-model-2026.12.25` of this repository:

| File | SHA-256 |
|---|---|
| `kanana-1.5-2.1b-label-chain-avg-9k-Q4_K_M.gguf`, for a server | `4ee65dfa36917f6d13336a96ec63dc3f666b14b541bc95c2ea0c911044622960` |
| `kanana-1.5-2.1b-label-chain-s0-9k.tar.gz`, what the first run learned | `38987c242b86121187dc4c42ea51943e0c623483a4d156a69e7e7d7c904bf7b6` |
| `kanana-1.5-2.1b-label-chain-s1-9k.tar.gz`, the second | `409a3559f38b0b99e38229f94c0ce3cc022b128b6c7f082c40b902a695536b8e` |
| `kanana-1.5-2.1b-label-chain-s2-9k.tar.gz`, the third | `f713127b299bd1bdbc32807b35f84b1ed8aad0d2296735090685f3a385d29069` |

[Train it again](#train-it-again) says how to rebuild them and why the result need not be the very same file.

## The extractor

`extractor/` compares three things for a small text model: training, prompts, and splitting the job into steps. Code only adds 12 hours for 오후, checks that the times are valid and refuses text that the model invented. It never looks for a time itself.

| Workflow | Requests | The model writes |
|---|---:|---|
| `single` | 1 | `15:00 치과`, or 없음 when there is no time |
| `chain` | 1 | Four lines: is there a time, the clock as written, AM or PM, the text without the time |
| `steps2` | 2 | The time, then the text |
| `steps4` | 4 | Each line of `chain` as a request of its own |

`chain` is the one to use. After training, the others score about the same on usual entries, and worse when the time does not fit the activity, see [HISTORY.md](HISTORY.md#workflows-after-training).

### Is it reading, or repeating what it learned?

A model that learns answers by heart looks good on phrases like its training phrases and fails on others. These sets show the difference. Training phrases that resemble any test case are dropped before training.

The training phrases have six rounds in `phrases.jsonl`: the first 2,557 cover ways to write a time, the next 2,509 the lives of 60 invented people, the next 984 those of 36 more, two thirds of whom live at unusual hours, because the model had come to trust the activity more than a written `am` ([why](HISTORY.md#more-phrases)). The next 1,918, about 84 more people, aim at the kinds of mistakes that remained in `check`: times that only the situation tells, times written as bare numbers, and words that must stay. The next 1,311 are about shift work, by 84 people who work shifts or live with someone who does ([why](HISTORY.md#a-harder-test)). The last 1,227 are on trial in [four approaches side by side](HISTORY.md#four-approaches-side-by-side); the finished model did not see them. None of these people appears in a test. Second readers who did not see the answers labelled 6,030 phrases of the last four rounds. They differed on one, which was removed. Writers and readers were all AI models, so this finds slips, not views that such models share.

| Set | Cases | Who wrote it | Use |
|---|---:|---|---|
| `validation` | 284 | The six AI writers of the first 2,557 training phrases | Choosing. Too easy to show weak spots |
| `check` | 595 | Three other AI writers, as 28 invented people with their month. They knew neither the training phrases nor the test cases, and were not asked for any kind of notation | Choosing, and reading the mistakes |
| `hard` | 624 | Two more, as 30 other people, asked for entries that need a moment of thought but that every Korean reads the same way | Choosing between good models, and reading the mistakes. Harder than real life, so its scores say nothing about daily use |
| `unseen` | 813 | Three more, as 45 other people, with the same instructions as `hard` | Choosing between [ways to train](HISTORY.md#four-approaches-side-by-side). Only counts are looked at, never the mistakes, so that no phrase is written because of them |
| `sealed` | 743 | Three more, as 30 other people | **Only for a finished model.** Scored on 2026-12-24 for the first finished model and on 2026-12-25 for the last one. Its mistakes are still unread |
| `sealed-hard` | 587 | Two more, as 30 other people, with the same instructions as `hard` | **Only for a finished model.** Scored on 2026-12-25, its mistakes are unread. `hard` decided what the last training phrases are about, so only this set can show how much they help |
| `human` | 399 | People: Korean voice commands from [MASSIVE 1.1](https://github.com/alexa/massive) (CC BY 4.0) and booking dialogues from [KLUE WoS 1.1](https://github.com/KLUE-benchmark/KLUE) (CC BY-SA 4.0), with a clock time or another number. Texts unchanged, times normalised | **Only for a finished model.** Another style than a calendar, so it shows whether the model knows times or only our phrases |
| `check-variants`, `sealed-variants` | 1,032 and 1,086 | Code: every case with another time in place of its own, without its time, and with another number (`3시간`, `5층`) in its place | A model that guesses the time from the activity, or remembers a phrase, fails here |
| `scored` | 961 | The [cases](#cases) above and `notations.jsonl` | Scored since the start, so good for comparing with older steps, but no longer fresh |

Two readers labelled `check`, `hard`, `unseen`, `sealed` and `sealed-hard` without seeing each other's answers. They agreed on 98.4% of 1,350 entries. Where both readings are possible, both count as right; the 12 entries where a time could also be none, or without agreement, were left out. In `hard` they agreed on 658 of 660 entries; three where a time could also be none were left out, and 33 that resembled a training phrase or another test. In `sealed-hard` they agreed on 657 of 660; 10 where the time is unclear and 63 that resembled something were left out. In `unseen` they agreed on 890 of 900; 19 where the time is unclear and 68 that resembled something were left out. In `check` and `sealed`, `mixed` entries are what a person would type and mostly have no time, and in `timed` entries the person noted one.

## Set up on another machine

`benchmark.py` needs Python 3.12 or later and [Ollama](https://ollama.com), and no Python packages.

```bash
cd docs/local-models
python3 -m unittest                              # no model needed
ollama pull qwen3.5:4b
python3 benchmark.py qwen3.5:4b
```

- `--quick` prints a rough score from 30 `dev` cases without saving it. Use it to pick the models worth a full run.
- `--split real ampm` scores only those cases, `--failures dev` prints the failed ones with the model's answers.
- `--cpu-speed` also measures speed and RAM without a GPU. Keep the machine idle, and set `OLLAMA_NUM_PARALLEL=1`, because memory grows with parallel requests and the backend sends one at a time.
- `--url` and `--hardware` select an Ollama server on another machine and name that machine in the report.
- `--openai-url` scores a model behind an API, for example the one in production. It sends only the texts of the case files:

  ```bash
  GEMINI_API_KEY=... python3 benchmark.py gemma-4-31b-it \
    --openai-url https://generativelanguage.googleapis.com/v1beta/openai
  ```

Commit `results.json` and `RESULTS.md` after a run. Model answers are cached in `build/local-models/`, which is not in git, so an interrupted run continues where it stopped. Delete a model's files there after pulling a new version under the same name.

### Train it again

Everything the training depends on is in git or has a fixed version: the phrases, the code, the seeds, the packages in `extractor/requirements.txt` (used with Python 3.13) and the revision of the base model. One run takes about 3 hours on 4 CPU cores and needs 16 GB of memory.

```bash
cd docs/local-models/extractor
W=$(cd ../../.. && pwd)/build/local-models
python3 -m venv $W/venv && . $W/venv/bin/activate && pip install -r requirements.txt
hf download kakaocorp/kanana-1.5-2.1b-instruct-2505 --revision 7df4bc35ccd610e451809d7106e1c3cf82bfd44c --local-dir $W/kanana-1.5-2.1b
python3 run.py train --base $W/kanana-1.5-2.1b --workflows chain --seeds 0 1 2 --tag=-9k     # 9004 rows, 3375 steps each
python3 run.py average --base $W/kanana-1.5-2.1b --workflows chain --seeds 0 1 2 --tag=-9k   # one adapter from the three
python3 run.py export --base $W/kanana-1.5-2.1b --adapter kanana-1.5-2.1b-label-chain-avg-9k --llama-cpp DIR --quantize DIR/build/bin/llama-quantize
```

- **On the same kind of machine** the loss repeats to every printed digit.
- **On another processor or a GPU** the sums are rounded differently, so the result is another file that should be about as good. Three runs with other seeds differed by up to 1.5 points on `check` and 2 on `hard`. Score it before using it.
- **To use exactly the model that was tested, keep its files.** Nothing in git can replace them.
- **From the three adapters of the release** `average` and `export` make the tested file again, byte for byte. That was checked with the llama.cpp that `llama_cpp_python` 0.3.38 contains, on the machine that trained them.

## Cases

| Split | Cases | Content | Use |
|---|---:|---|---|
| `real` | 224 | Anonymised schedules from the live service | Scoring only. The best guess of what users would see |
| `realistic` | 150 | Written phrases, a third of them with a number or title that looks like a time | Scoring only. Shows how well fakes are rejected |
| `ampm` | 124 | A bare hour where the activity decides between AM and PM | Scoring only |
| `holdout` | 101 | Many notations | Scoring only |
| `dev` | 122 | Many notations | Tuning prompts. `extractor/` treats it as scored |
| `notations` | 240 | Notations that are easy to misread, such as ranges where only one end shows that it is a time (`9-2:30`); 90 have no time | Scoring only, by `extractor/`. In `notations.jsonl`, not part of `benchmark.py` |

Rules that keep the scores honest:

- Tune only on `dev` or on new phrases. Do not read failures of the other splits while tuning, and do not add phrases from them to a prompt or the training data. `extractor/run.py` drops training phrases that resemble a scored case, and tests check the phrases and the prompts.
- Write phrases that people would really put on a calendar. Contrived look-alikes made earlier scores meaningless.
- An accepted text only deletes from the original. When people would disagree about a time, accept both readings or leave the case out.
- `real` is not fully unseen. The gaps of a rule-based parser, which has since been removed, were listed after looking at its first scores, and at least `0시축제` came from the `real` cases ([details](HISTORY.md#fixing-the-rules)). Only new real schedules can give a fully independent score.
- `real_cases.jsonl`: names, places, dates and times were replaced with invented ones that keep the notation, spacing and typos; the answers were changed with them and corrected by hand. This repository is public, so anonymise new entries the same way and leave out anything sensitive that a friend of the user could still recognise. Entries without a time are the ones most likely to be mistaken for one, not a random sample.

`times` lists the accepted `[start, end]` pairs and `contents` the accepted texts. Both are `null` when the schedule must stay unchanged; `contents` may then also be left out.

## Scores

`benchmark.py` lets the model do the whole job, like production today. It sends the prompt that it reads from `ScheduleTimeParsingService.kt`, the model returns the times and the new text, and the answer is validated like in `ScheduleTimeParsingWorker`.

`RESULTS.md` shows, for each group of cases, the share of correct and of **harmful** results: a wrong time or a wrong text that the user would see. A missed time is not harmful, because the schedule stays as the user wrote it. With 100 to 220 cases per group, differences of less than about 10 points can be chance.

The row "gemma-4-31b-it, stored results" is the comparison with today's model. It counts what production had stored for the original entries behind the `real` cases, so it exists only for that group. It is not perfect either: it got 5 of 224 wrong, for example it left `까지` or `쯤` in the text, read `4:30` as 04:30 and took the name `0시축제` for midnight. The score flatters it, because the expected answers started from its own results and were corrected only where a second look found a mistake. To measure it on the other groups, use `--openai-url` as shown above.

`results.json` also has the results per category, **altered** answers (characters that deleting parts of the original cannot produce) and **invalid** ones (unreadable). Memory without a GPU is the resident memory of the model process. Seconds are the median for one call at a time with the model loaded and the prompt cached.

## Next steps

1. **Measure `gemma-4-31b-it` on the same sets.** It has only been measured on `real`. Needs a Gemini API key.
2. **New real schedules.** All other sets are written by an AI or are not calendar texts, and `real` is small.
3. **Move it to the backend** behind the current service, and keep the Gemini API as the fallback until the results agree.
