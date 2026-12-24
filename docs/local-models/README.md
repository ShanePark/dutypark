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

In progress, 2026-12-24. A small model, Kanana 1.5 2.1B, trained on 6,050 written phrases, does the whole job without any rule. The setup is settled: the workflow `chain`, the prompt `label`, all phrases, 3 epochs. The first run with it gets 99.0% of `check` right and 99.4% when the times are changed, see [HISTORY.md](HISTORY.md#unusual-hours). An earlier run with fewer phrases got 96.4% of the 224 real schedules, today's model 97.8%.

As one file of 1.4 GB on a server with 4 CPU cores it gets 98.5% of `check`, needs 1.2 s per schedule and at most 2.3 GB of memory.

**Still open:** two more runs with other seeds, and then the sets below, which have not been scored yet.

It counts as ready when it passes all of this. The limits were set before the `sealed` and `human` sets were ever scored:

| Check | Limit |
|---|---|
| `sealed`, natural mix | at least 97% correct, at most 2% harmful |
| `sealed`, every entry with a time | at least 95% correct |
| `human`, only the time counts | at least 95% correct |
| `sealed-variants` | at least 97% correct |
| Training more than once | the average of 3 seeds passes, not the best one |
| As one file on a CPU server | within 1 point of the above, under 10 s per schedule and 3 GB of memory |

## The extractor

`extractor/` compares three things for a small text model: training, prompts, and splitting the job into steps. Code only adds 12 hours for 오후, checks that the times are valid and refuses text that the model invented. It never looks for a time itself.

| Workflow | Requests | The model writes |
|---|---:|---|
| `single` | 1 | `15:00 치과`, or 없음 when there is no time |
| `chain` | 1 | Four lines: is there a time, the clock as written, AM or PM, the text without the time |
| `steps2` | 2 | The time, then the text |
| `steps4` | 4 | Each line of `chain` as a request of its own |

### Is it reading, or repeating what it learned?

A model that learns answers by heart looks good on phrases like its training phrases and fails on others. These sets show the difference. Training phrases that resemble any test case are dropped before training.

The training phrases have three rounds in `phrases.jsonl`: the first 2,557 cover ways to write a time, the next 2,509 the lives of 60 invented people, and the last 984 those of 36 more, two thirds of whom live at unusual hours, because the model had come to trust the activity more than a written `am` ([why](HISTORY.md#more-phrases)). None of these people appears in a test. Second readers who did not see the answers labelled 2,670 of the last two rounds. They differed on one, which was removed. Writers and readers were all AI models, so this finds slips, not views that such models share.

| Set | Cases | Who wrote it | Use |
|---|---:|---|---|
| `validation` | 284 | The six AI writers of the first 2,557 training phrases | Choosing. Too easy to show weak spots |
| `check` | 595 | Three other AI writers, as 28 invented people with their month. They knew neither the training phrases nor the test cases, and were not asked for any kind of notation | Choosing, and reading the mistakes |
| `sealed` | 743 | Three more, as 30 other people | **Only for the finished model.** Nobody reads the mistakes before the work is done |
| `human` | 399 | People: Korean voice commands from [MASSIVE 1.1](https://github.com/alexa/massive) (CC BY 4.0) and booking dialogues from [KLUE WoS 1.1](https://github.com/KLUE-benchmark/KLUE) (CC BY-SA 4.0), with a clock time or another number. Texts unchanged, times normalised | **Only for the finished model.** Another style than a calendar, so it shows whether the model knows times or only our phrases |
| `check-variants`, `sealed-variants` | 1,032 and 1,086 | Code: every case with another time in place of its own, without its time, and with another number (`3시간`, `5층`) in its place | A model that guesses the time from the activity, or remembers a phrase, fails here |
| `scored` | 961 | The [cases](#cases) above and `notations.jsonl` | Scored since the start, so good for comparing with older steps, but no longer fresh |

Two readers labelled `check` and `sealed` without seeing each other's answers. They agreed on 98.4% of 1,350 entries. Where both readings are possible, both count as right; the 12 entries where a time could also be none, or without agreement, were left out. In both sets, `mixed` entries are what a person would type and mostly have no time, and in `timed` entries the person noted one.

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

1. **Finish the extractor:** train seeds 1 and 2, convert the model for a server, then score `sealed` and `human` once.
2. **Measure `gemma-4-31b-it` on the same sets.** It has only been measured on `real`. Needs a Gemini API key.
3. **New real schedules.** All other sets are written by an AI or are not calendar texts.
4. **Move it to the backend** behind the current service, and keep the Gemini API as the fallback until the results agree.
