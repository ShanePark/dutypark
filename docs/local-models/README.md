# Local models

Tests and experiments for running Dutypark's AI features on small local models instead of an external API.

The first and so far only job is **schedule time**: can a local model replace `gemma-4-31b-it`, called through the Gemini API, in `ScheduleTimeParsingService`? It has to find the time in a short Korean schedule text and remove it from the text: `치과 3시` becomes `치과` at 15:00.

This directory holds the test cases, the scoring tool and the current approach. If you take over the work, read [Status](#status) first. [HISTORY.md](HISTORY.md) records everything that was tried, with the effect and the decision of each step. The latest scores of the benchmark are in [RESULTS.md](RESULTS.md).

| File | Purpose |
|---|---|
| `benchmark.py` | Asks a model, scores the answers, writes `results.json` and `RESULTS.md` |
| `cases.jsonl`, `real_cases.jsonl` | Test cases of the benchmark |
| `notations.jsonl` | 240 more scored phrases, used by `extractor/` |
| `extractor/` | The current approach, a small text model that does the whole job: `phrases.jsonl` has its training phrases, `workflows.py` the prompts and requests, `run.py` asks, trains and compares. See [The extractor](#the-extractor) |
| `test_benchmark.py` | Tests of the cases, the scoring, the report and `extractor/` |
| `HISTORY.md` | What was tried, in the order it happened |

Nothing here is used by the backend yet.

## Status

TODO(main agent)

## The extractor

TODO(main agent)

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

TODO(main agent)
