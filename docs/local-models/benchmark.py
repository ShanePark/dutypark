#!/usr/bin/env python3
"""Benchmark small local models on a job of the backend: extracting the time from Korean schedule text. See README.md."""
import argparse
import hashlib
import json
import os
import platform
import re
import statistics
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CASES = HERE / "cases.jsonl"
REAL_CASES = HERE / "real_cases.jsonl"
RESULTS = HERE / "results.json"
REPORT = HERE / "RESULTS.md"
RAW = ROOT / "build" / "local-models"
SERVICE = ROOT / ("src/main/kotlin/com/tistory/shanepark/dutypark/schedule/timeparsing/service/"
                  "ScheduleTimeParsingService.kt")
DATE = "2025-01-15"
SPLITS = ("dev", "holdout", "realistic", "ampm", "real")
PRODUCTION_MODEL = "gemma-4-31b-it"
SPLIT_TITLES = {"real": "Real schedules", "realistic": "Realistic, with fakes", "ampm": "AM or PM from the activity",
                "holdout": "Many notations", "dev": "Many notations (used for tuning)"}
OUTCOMES = ("correct", "kept", "wrong_time", "wrong_text")
SPEED_TEXTS = ("치과 3시", "테니스 2시~4시", "병원 2시쯤", "3층 카페", "오전 9시 출근", "저녁 7시 회식")


# --- cases and prompts -------------------------------------------------------------------------

def case_lines():
    return CASES.read_text(encoding="utf-8") + REAL_CASES.read_text(encoding="utf-8")


def load_cases():
    return [json.loads(line) for line in case_lines().splitlines()]


def quick_cases(cases, per_category=3):
    """A small fixed subset with every category. It uses dev cases, so its failures may be read while tuning."""
    picked = {}
    for case in sorted((c for c in cases if c["split"] == "dev"), key=lambda c: fingerprint(c["text"])):
        picked.setdefault(case["category"], []).append(case)
    return [case for category in sorted(picked) for case in picked[category][:per_category]]


def production_prompt():
    """The prompt the backend sends, read from its source so that the benchmark cannot drift from it."""
    source = SERVICE.read_text(encoding="utf-8")
    body = re.search(r'return """\n(.*?)\n\s*"""\.trimIndent\(\)', source, re.S).group(1)
    lines = body.split("\n")
    indent = min(len(line) - len(line.lstrip()) for line in lines if line.strip())
    prompt = "\n".join(line[indent:] for line in lines)
    if "$jsonRequest" not in prompt:
        raise ValueError(f"cannot find the prompt in {SERVICE}")
    return prompt


def build_prompt(strategy, text):
    """What the backend sends for this text. The only strategy left is "generate": the model does everything."""
    request = json.dumps({"date": DATE, "content": text}, ensure_ascii=False, separators=(",", ":"))
    return production_prompt().replace("$jsonRequest", request)


def fingerprint(text):
    return hashlib.sha256(text.encode()).hexdigest()[:10]


# --- interpreting answers ----------------------------------------------------------------------

def last_json_object(answer, required):
    """The last JSON object with the required keys, like ScheduleTimeParsingService does."""
    answer = re.split(r"</(?:thought|think|thinking)>", answer, flags=re.I)[-1]
    for match in reversed(list(re.finditer(r"\{", answer))):
        try:
            value, _ = json.JSONDecoder().raw_decode(answer, match.start())
        except ValueError:
            continue
        if isinstance(value, dict) and all(key in value for key in required):
            return value
    return None


def interpret(strategy, text, answer):
    """(what the app would store or None if it keeps the text, whether the answer was unusable)."""
    value = last_json_object(answer, ("result", "hasTime"))
    if value is None:
        return None, True
    if value["result"] is not True or value["hasTime"] is not True:
        return None, False
    try:
        start, end = (datetime.fromisoformat(value[key]) for key in ("startDateTime", "endDateTime"))
    except (KeyError, TypeError, ValueError):
        return None, True
    # ScheduleTimeParsingWorker rejects these and keeps the schedule as it was.
    if start.date().isoformat() != DATE or end.date().isoformat() != DATE or end < start:
        return None, False
    return {"start": f"{start:%H:%M}", "end": f"{end:%H:%M}", "content": str(value.get("content") or "")}, False


def tidy(text):
    return re.sub(r"[ \t]+", " ", text).strip()


def judge(case, stored):
    """One of OUTCOMES, from what a user would see on the calendar."""
    if stored is None:
        return "kept" if case["times"] else "correct"
    if not case["times"] or [stored["start"], stored["end"]] not in case["times"]:
        return "wrong_time"
    shown = stored["content"].strip() or case["text"]  # Schedule.content() falls back to the original
    return "correct" if tidy(shown) in case["contents"] else "wrong_text"


def is_altered(text, content):
    """True when the content has characters that deleting parts of the original cannot produce."""
    remaining = iter(re.sub(r"\s", "", text))
    return not all(char in remaining for char in re.sub(r"\s", "", content))


def summarize(cases, stored_by_text, invalid=()):
    summary = {}
    for split in dict.fromkeys(case["split"] for case in cases):
        counts = dict.fromkeys((*OUTCOMES, "altered", "invalid", "total"), 0)
        categories = {}
        for case in (c for c in cases if c["split"] == split):
            stored = stored_by_text[case["text"]]
            outcome = judge(case, stored)
            counts[outcome] += 1
            counts["total"] += 1
            counts["invalid"] += case["text"] in invalid
            counts["altered"] += stored is not None and is_altered(case["text"], stored["content"])
            passed, total = categories.get(case["category"], (0, 0))
            categories[case["category"]] = (passed + (outcome == "correct"), total + 1)
        summary[split] = {**counts, "categories": {k: f"{a}/{b}" for k, (a, b) in sorted(categories.items())}}
    return summary


# --- model clients -----------------------------------------------------------------------------

def post(url, body, headers=None, timeout=300):
    request = urllib.request.Request(url, json.dumps(body).encode(),
                                     {"Content-Type": "application/json", **(headers or {})})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


class Ollama:
    def __init__(self, url, model):
        self.url, self.model = url.rstrip("/"), model
        self.think, self.json_mode = {"think": False}, {"format": "json"}

    def chat(self, prompt, **options):
        json_mode = self.json_mode
        body = {"model": self.model, "messages": [{"role": "user", "content": prompt}], "stream": False,
                "keep_alive": "10m", **json_mode, **self.think,
                "options": {"temperature": 0, "seed": 1, "num_ctx": 3072, "num_predict": 250, **options}}
        try:
            return post(f"{self.url}/api/chat", body)
        except urllib.error.HTTPError as error:
            message = error.read().decode()
            if self.think and "think" in message:
                self.think = {}
                return self.chat(prompt, **options)
            # Some chat templates fail in JSON mode. The backend does not use it either.
            if json_mode and "does not match the expected" in message:
                self.json_mode = {}
                return self.chat(prompt, **options)
            raise RuntimeError(message) from error

    def ask(self, prompt):
        return self.chat(prompt)["message"]["content"]

    def describe(self):
        details = post(f"{self.url}/api/show", {"model": self.model})["details"]
        info = {"params": details.get("parameter_size"), "quantization": details.get("quantization_level")}
        for key, path in (("disk_gb", "tags"), ("loaded_gb", "ps")):
            with urllib.request.urlopen(f"{self.url}/api/{path}", timeout=30) as response:
                sizes = [m["size"] for m in json.load(response)["models"] if m["name"] == self.model]
            if sizes:
                info[key] = round(sizes[0] / 1e9, 1)
        return info

    def speed(self, **options):
        """Median seconds per call with a loaded model and a cached prompt prefix, one call at a time."""
        seconds = []
        for text in SPEED_TEXTS:
            reply = self.chat(build_prompt("generate", text), **options)
            seconds.append((reply["prompt_eval_duration"] + reply["eval_duration"]) / 1e9)
        return round(statistics.median(seconds[1:]), 2)


def runner_ram_gb():
    """Resident memory of the local Ollama model process, or None when it cannot be read."""
    sizes = []
    for status in Path("/proc").glob("[0-9]*/status"):
        try:
            command = (status.parent / "cmdline").read_bytes()
            if b"llama-server" in command.split(b"\0")[0] or b"ollama\0runner" in command:
                sizes.append(int(re.search(r"VmRSS:\s*(\d+) kB", status.read_text()).group(1)) * 1024 / 1e9)
        except (OSError, AttributeError):
            continue
    return round(max(sizes), 1) if sizes else None


class OpenAiCompatible:
    """For hosted models such as the one in production. Quality only; speed depends on the network."""

    def __init__(self, url, model, api_key, rpm):
        self.url, self.model, self.api_key, self.interval = url.rstrip("/"), model, api_key, 60 / rpm

    def ask(self, prompt):
        body = {"model": self.model, "messages": [{"role": "user", "content": prompt}], "temperature": 0}
        for attempt in range(5):
            time.sleep(self.interval)
            try:
                reply = post(f"{self.url}/chat/completions", body, {"Authorization": f"Bearer {self.api_key}"})
                return reply["choices"][0]["message"]["content"] or ""
            except urllib.error.HTTPError as error:
                if attempt == 4 or not (error.code == 429 or error.code >= 500):
                    raise RuntimeError(error.read().decode()) from error
                time.sleep(10 * 2 ** attempt)


# --- running -----------------------------------------------------------------------------------

def collect(client, model, cases, parallel):
    """Answers by text. Finished answers are cached, so an interrupted run or new cases only add calls."""
    RAW.mkdir(parents=True, exist_ok=True)
    path = RAW / (re.sub(r"[^\w.-]+", "_", model) + ".generate.jsonl")  # the name of the caches that already exist
    cache = dict(json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()) if path.exists() else {}
    prompts = {case["text"]: build_prompt("generate", case["text"]) for case in cases}
    missing = [prompt for prompt in prompts.values() if fingerprint(prompt) not in cache]
    with path.open("a", encoding="utf-8") as file, ThreadPoolExecutor(parallel) as pool:
        for prompt, answer in zip(missing, pool.map(client.ask, missing)):
            cache[fingerprint(prompt)] = answer
            file.write(json.dumps([fingerprint(prompt), answer], ensure_ascii=False) + "\n")
            file.flush()
    return {text: cache[fingerprint(prompt)] for text, prompt in prompts.items()}


def score(cases, answers):
    interpreted = {text: interpret("generate", text, answer) for text, answer in answers.items()}
    stored = {text: value for text, (value, _) in interpreted.items()}
    return stored, summarize(cases, stored, {text for text, (_, bad) in interpreted.items() if bad})


def versions(splits=SPLITS):
    """Fingerprints of what a score depends on, to mark the scores that are out of date."""
    prompt, cases = production_prompt(), load_cases()
    return {split: fingerprint(prompt + "\n".join(json.dumps(c) for c in cases if c["split"] == split))
            for split in splits}


def save(entry):
    entries = json.loads(RESULTS.read_text(encoding="utf-8")) if RESULTS.exists() else []
    old = next((e for e in entries if e["model"] == entry["model"]), {})
    if "speed" in old:
        entry["speed"] = {**old["speed"], **entry.get("speed", {})}
    entry["versions"] = {**old.get("versions", {}), **entry["versions"]}
    for field in ("params", "quantization", "disk_gb", "loaded_gb", "cpu_ram_gb", "hardware", *SPLITS):
        if field in old:
            entry.setdefault(field, old[field])
    entries = sorted([e for e in entries if e["model"] != entry["model"]] + [entry], key=lambda e: e["model"])
    RESULTS.write_text(json.dumps(entries, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    REPORT.write_text(render_report(entries), encoding="utf-8")


def print_failures(cases, stored, answers=None):
    for case in cases:
        got = stored[case["text"]]
        outcome = judge(case, got)
        if outcome == "correct":
            continue
        times = " or ".join("~".join(dict.fromkeys(pair)) for pair in case["times"] or [])
        expected = f"{times} {case['contents'][0]!r}" if times else "unchanged"
        shown = f"{'~'.join(dict.fromkeys((got['start'], got['end'])))} {got['content']!r}" if got else "unchanged"
        print(f"  {outcome:10} {case['text']!r}: expected {expected}, got {shown}")
        if answers:
            print(f"             answer: {' '.join(answers[case['text']].split())[:300]}")


def hardware():
    cpu = platform.processor()
    if Path("/proc/cpuinfo").exists():
        cpu = re.search(r"model name\s*:\s*(.*)", Path("/proc/cpuinfo").read_text()).group(1)
    return cpu


def run_quick(args, client):
    """A rough score in a few minutes. It is printed but not saved, because the report compares full runs."""
    cases = quick_cases(load_cases())
    answers = collect(client, args.model, cases, 1 if args.openai_url else args.parallel)
    stored, summary = score(cases, answers)
    counts = summary["dev"]
    print(f"{args.model} quick {counts['correct']}/{counts['total']}",
          {key: counts[key] for key in (*OUTCOMES[1:], "altered", "invalid")})
    if args.failures:
        print_failures(cases, stored, answers)


def run(args):
    cases = [case for case in load_cases() if case["split"] in args.split]
    hosted = args.openai_url is not None
    client = (OpenAiCompatible(args.openai_url, args.model, os.environ[args.api_key_env], args.rpm) if hosted
              else Ollama(args.url, args.model))
    if args.quick:
        return run_quick(args, client)
    answers = collect(client, args.model, cases, 1 if hosted else args.parallel)
    stored, summary = score(cases, answers)
    entry = {"model": args.model, "date": date.today().isoformat(), "versions": versions(args.split), **summary}
    if not hosted and not args.no_speed:
        entry["speed"] = {"default": client.speed()}
        entry.update(client.describe())
        if args.cpu_speed:
            entry["speed"]["cpu"] = client.speed(num_gpu=0)
            entry["cpu_ram_gb"] = runner_ram_gb()
        entry["hardware"] = args.hardware or hardware()
    save(entry)
    for split, counts in summary.items():
        print(args.model, split, {key: counts[key] for key in (*OUTCOMES, "altered", "invalid", "total")})
    if args.failures:
        print_failures([c for c in cases if c["split"] == args.failures], stored, answers)


# --- reporting ---------------------------------------------------------------------------------

def render_report(entries):
    current = versions()
    percent = lambda counts, *outcomes: round(100 * sum(counts[o] for o in outcomes) / counts["total"])
    totals = {split: sum(case["split"] == split for case in load_cases()) for split in SPLITS}
    lines = ["# Local model results: schedule time", "",
             "Generated by `benchmark.py`; do not edit. [README.md](README.md) explains the columns.", "",
             "Each cell shows the share of **correct** cases, then the share of harmful ones: a wrong time or text the user "
             "would see. The rest are missed times, which leave the schedule as the user wrote it. `-` means not measured. "
             "Differences of less than about 10 points can be chance.", "",
             "| Model | "
             + " | ".join(f"{title} ({totals[split]} cases)" for split, title in SPLIT_TITLES.items()) + " |",
             "|---|" + "---:|" * len(SPLIT_TITLES)]
    stale = False

    def cell(entry, split):
        nonlocal stale
        if split not in entry:
            return "-"
        counts = entry[split]
        old = entry["versions"].get(split) != current[split]
        stale |= old
        return (f"**{percent(counts, 'correct')}%**, {percent(counts, 'wrong_time', 'wrong_text')}% harmful"
                + (" †" if old else ""))

    def name(entry):
        if entry["model"].startswith(PRODUCTION_MODEL):
            return f"**{entry['model']} via Gemini API (in use today)**"
        return entry["model"].split("/")[-1]

    entries = sorted(entries, key=lambda e: ([-percent(e[s], "correct") if s in e else 1 for s in SPLIT_TITLES], e["model"]))
    for e in entries:
        lines.append("| " + " | ".join((name(e), *(cell(e, split) for split in SPLIT_TITLES))) + " |")
    if stale:
        lines += ["", "† The cases or the prompt changed since. Run it again before comparing."]
    fields = {"disk_gb": "Download, GB", "loaded_gb": "Memory when loaded, GB", "cpu_ram_gb": "Memory without a GPU, GB"}
    measured = [e for e in entries if "speed" in e]
    if measured:
        lines += ["", "## Size and speed", "",
                  "| Model | Parameters | Quantization | " + " | ".join(fields.values())
                  + " | Seconds per call | Seconds per call without a GPU |", "|---|---:|---|" + "---:|" * 5]
        for e in measured:
            cells = [name(e), *(e.get(key) or "-" for key in ("params", "quantization", *fields)),
                     e["speed"].get("default", "-"), e["speed"].get("cpu", "-")]
            lines.append("| " + " | ".join(map(str, cells)) + " |")
    machines = sorted({e["hardware"] for e in entries if "hardware" in e})
    if machines:
        lines += ["", "Speed and memory measured on: " + "; ".join(machines) + "."]
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", help="name of the model in Ollama or behind --openai-url")
    parser.add_argument("--quick", action="store_true", help="only print a rough score from 30 cases")
    parser.add_argument("--split", nargs="+", choices=SPLITS, default=SPLITS, help="score only these cases")
    parser.add_argument("--url", default="http://localhost:11434", help="Ollama server")
    parser.add_argument("--parallel", type=int, default=4, help="concurrent scoring calls; speed is always sequential")
    parser.add_argument("--no-speed", action="store_true", help="skip speed and memory")
    parser.add_argument("--cpu-speed", action="store_true", help="also measure speed and RAM without a GPU")
    parser.add_argument("--hardware", help="label for the machine, for example when Ollama runs elsewhere")
    parser.add_argument("--failures", choices=SPLITS, help="print the failed cases of one split and the answers")
    parser.add_argument("--openai-url", help="use an OpenAI-compatible API instead of Ollama")
    parser.add_argument("--api-key-env", default="GEMINI_API_KEY", help="environment variable with its key")
    parser.add_argument("--rpm", type=float, default=15, help="request limit for --openai-url")
    run(parser.parse_args())


if __name__ == "__main__":
    sys.exit(main())
