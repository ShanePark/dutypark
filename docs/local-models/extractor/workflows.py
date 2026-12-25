"""The questions a model is asked, how its answers are read, and the workflows built from them. Needs no torch.

A workflow is a list of requests. "single" and "chain" ask once, "steps2" and "steps4" send one request per decision:
is there a time, which clock time, AM or PM, and the text without the time. No rule reads the entry itself; code only
adds 12 hours for 오후 and refuses text that the model invented."""
import functools
import json
import random
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import benchmark

# check and hard: may be read to find weak spots. unseen: chooses between models, its mistakes are not read.
# The others: scored when the work is finished, never read before.
TESTS = ("check", "hard", "sealed", "human", "sealed-hard", "unseen")
NOTHING, EXISTS = "없음", "있음"
CLOCK = r"(?:[01]?\d|2[0-3]):[0-5]\d"
RANGE = re.compile(rf"(?<![\d:])({CLOCK})(?:\s*[~-]\s*({CLOCK}))?(?![\d:])")
HALVES = re.compile(r"(오전|오후)(?:\s*~\s*(오전|오후))?")

TIMES = ("시각은 몇 시인지를 말한다. 인원, 층, 날짜, 나이, 금액, 걸리는 시간, 점수, 비율, 버전, 번호와 이름 속 숫자는 시각이 아니다. "
         "저녁 약속처럼 숫자가 없거나 이따가처럼 막연한 말도 시각이 아니다. "
         "불가능하거나 앞뒤가 안 맞는 시각, 끝이 시작보다 이른 범위, 범위가 아닌 여러 시각도 없음으로 본다.")
HALF = ("오전과 오후 두 말로만 답한다. 새벽과 아침은 오전, 낮과 저녁과 밤은 오후다. 그런 말이 있으면 그대로 따르고, 없으면 활동으로 판단한다. 회식 7시는 오후, 출근 7시는 오전이다. "
        "단서가 없으면 1~6시는 오후, 7~11시는 오전이다. 12시는 낮이면 오후, 자정이면 오전이다. 범위의 끝은 시작 바로 다음에 오는 시각이다.")
REST = ("시각과 거기 붙은 오전, 오후, 에, 부터, 까지, 쯤과 빈 괄호만 지운다. 나머지는 오타, 조사, 요일, 띄어쓰기까지 한 글자도 바꾸거나 더 지우지 않는다. "
        "회식은 7시 족발집은 회식은 족발집이 된다.")
# task: (what to do, what to know)
TASKS = {
    "single": ("일정의 시각을 24시간제로 쓰고 한 칸 띄어 시각을 뺀 나머지 문구를 써라. 범위는 09:00~14:30처럼 쓴다. 시각이 없으면 없음이라고만 써라.",
               (TIMES, HALF, REST)),
    "chain": ("일정에 시각이 없으면 없음이라고만 써라. 있으면 네 줄로 써라. 첫 줄은 있음, 둘째 줄은 적힌 대로의 시각(범위는 9:00~2:30), "
              "셋째 줄은 오전 또는 오후(범위는 오전~오후), 넷째 줄은 시각을 뺀 나머지 문구다.", (TIMES, HALF, REST)),
    "exists": ("일정에 시각이 있으면 있음, 없으면 없음이라고만 써라.", (TIMES,)),
    "clock": ("일정에 적힌 시각을 숫자로만 써라. 세시반은 3:30, 19시는 19:00, 9시~2시반은 9:00~2:30처럼 쓴다.", ()),
    "half": ("일정의 시각이 오전인지 오후인지만 써라. 범위는 오전~오후처럼 시작과 끝을 쓴다.", (HALF,)),
    "time": ("일정의 시각을 24시간제로만 써라. 범위는 09:00~14:30처럼 쓴다. 시각이 없으면 없음이라고만 써라.", (TIMES, HALF)),
    "text": ("일정에서 시각을 뺀 나머지 문구만 써라.", (REST,)),
}
WORKFLOWS = {"single": ("single",), "chain": ("chain",), "steps2": ("time", "text"), "steps4": ("exists", "clock", "half", "text")}
# production: what the backend sends to the 31B. label: only the name of the task, for trained models. short: what to do.
# guide: also what to know. shots: also SHOTS. many: the guide and 40 training phrases, the same for every entry.
# similar: the guide and the 8 training phrases most like the entry.
LEVELS = ("production", "label", "short", "guide", "shots", "many", "similar")
LABELS = {"single": "시각과 문구", "chain": "단계별 시각과 문구", "exists": "시각 유무", "clock": "시각 숫자", "half": "오전 오후", "time": "시각",
          "text": "시각 뺀 문구"}

# Written for the prompts, none of them a scored case. Every task renders its own answers from the same entries.
SHOTS = [
    {"text": "보일러 기사님 4시쯤", "start": "16:00", "end": "16:00", "content": "보일러 기사님"},
    {"text": "와인모임 8시 연남", "start": "20:00", "end": "20:00", "content": "와인모임 연남"},
    {"text": "6시반 새벽수영", "start": "06:30", "end": "06:30", "content": "새벽수영"},
    {"text": "도배 견적 오전 10시~1시", "start": "10:00", "end": "13:00", "content": "도배 견적"},
    {"text": "5학년 2반 준비물 챙기기", "start": None, "end": None, "content": None},
    {"text": "오후두시십분 스케일링", "start": "14:10", "end": "14:10", "content": "스케일링"},
    {"text": "창고정리(19:30-21:00) 3명", "start": "19:30", "end": "21:00", "content": "창고정리 3명"},
    {"text": "저녁에 장보기 2시간", "start": None, "end": None, "content": None},
    {"text": "커튼 실측 11시 아니면 4시", "start": None, "end": None, "content": None},
    {"text": "도자기 물레반 9-10:30 2층", "start": "09:00", "end": "10:30", "content": "도자기 물레반 2층"},
]


def written(time, text):
    """("3:00", "오후") for "15:00", but ("15:00", "오후") when the text has the 15 itself."""
    hour, minute = int(time[:2]), time[3:]
    numbers = {int(n) if len(n) < 3 else int(n[:-2]) for n in re.findall(r"\d+", text)}
    return f"{hour if hour in numbers else hour % 12 or 12}:{minute}", "오후" if hour >= 12 else "오전"


def twenty_four(clock, half):
    hour, minute = map(int, clock.split(":"))
    if hour <= 12:
        hour = hour % 12 + (12 if half == "오후" else 0)
    return f"{hour:02d}:{minute:02d}"


def pair(start, end):
    return start if start == end else f"{start}~{end}"


def expected(task, entry):
    """The right answer to a task, or None when the workflow would not ask it."""
    if entry["start"] is None:
        return NOTHING if task in ("single", "chain", "exists", "time") else None
    (first, half), (last, last_half) = written(entry["start"], entry["text"]), written(entry["end"], entry["text"])
    single = entry["start"] == entry["end"]
    time, clock = pair(entry["start"], entry["end"]), first if single else f"{first}~{last}"
    halves = half if single else f"{half}~{last_half}"
    return {"single": f"{time} {entry['content']}", "chain": f"{EXISTS}\n{clock}\n{halves}\n{entry['content']}", "exists": EXISTS,
            "clock": clock, "half": halves, "time": time, "text": entry["content"]}[task]


def context(task, entry):
    """What an earlier request found out and this one repeats."""
    if task == "half":
        return expected("clock", entry)
    return expected("time", entry) if task == "text" else None


def item(text, known):
    return f"일정: {text}" + (f"\n시각: {known}" if known else "")


def prompt(level, task, text, known=None, pool=()):
    """The chat messages of one request. Examples are earlier turns of the chat."""
    if level == "production":
        return [{"role": "user", "content": benchmark.build_prompt("generate", text)}]
    ask, facts = TASKS[task]
    system = LABELS[task] if level == "label" else ask if level == "short" else "\n\n".join((ask, *facts))
    turns = [("system", system)]
    fitting = [e for e in pool if expected(task, e) is not None] if level == "many" else ()
    for e in SHOTS if level == "shots" else fitting[-40:] if level == "many" else nearest(task, text, pool) if level == "similar" else ():
        if expected(task, e) is not None:
            turns += [("user", item(e["text"], context(task, e))), ("assistant", expected(task, e))]
    return [{"role": role, "content": content} for role, content in (*turns, ("user", item(text, known)))]


def nearest(task, text, pool, count=8):
    """The entries of the pool that share most character pairs with the text, the closest one last."""
    grams = bigrams(text)
    pool = [e for e in pool if expected(task, e) is not None and e["text"] != text]
    return sorted(pool, key=lambda e: len(grams & bigrams(e["text"])) / (len(grams | bigrams(e["text"])) or 1))[-count:]


def clean(reply):
    reply = re.sub(r"^일정:.*?\n답:", "", reply.strip(), flags=re.S)
    reply = re.split(r"\n\n|\n일정:", reply.strip())[0]
    reply = re.sub(r"^\s*(?:답|시각|나머지 문구|문구|일정)\s*:\s*", "", reply)
    return re.sub(r"""^(["'`])(.*)\1$""", r"\2", reply.strip(), flags=re.S).strip()


def read(task, reply):
    """The answer in the form of expected(), or None when it cannot be used. Tolerates the chatter of untuned models."""
    reply = clean(reply)
    if task == "text":
        return reply or None
    if task in ("single", "chain", "exists", "time") and reply.startswith(NOTHING):
        return NOTHING
    if task == "exists":
        return EXISTS if reply.startswith(EXISTS) else None
    if task == "half":
        found = HALVES.search(reply)
        return found and found[0].replace(" ", "")
    if task == "chain":
        lines = reply.split("\n", 3)
        clock, half = (RANGE.search(lines[1]), HALVES.search(lines[2])) if len(lines) == 4 else (None, None)
        time = clock and half and combine(clock[0], half[0])
        return time and f"{time} {lines[3].strip()}"
    found = RANGE.search(reply)
    if not found:
        return None
    if task == "clock":
        return f"{found[1]}~{found[2]}" if found[2] else found[1]  # 7:00~7:00 is the whole day shift
    time = pair(*(c.zfill(5) for c in (found[1], found[2] or found[1])))
    if task == "time":
        return time
    rest = reply[found.end():].lstrip(" ,:").rstrip()
    return f"{time} {rest}" if found.start() == 0 and rest else None


def combine(clock, halves):
    """"9:00~2:30" and "오전~오후" make "09:00~14:30". One word covers both ends."""
    clocks, halves = RANGE.search(clock).groups(), HALVES.search(halves).groups()
    start = twenty_four(clocks[0], halves[0])
    return pair(start, twenty_four(clocks[1], halves[1] or halves[0])) if clocks[1] else start


def store(text, time, content):
    """(what the app would store or None if it keeps the entry, whether the answer was unusable)."""
    if time is None or content is None or benchmark.is_altered(text, content):
        return None, True
    start, _, end = time.partition("~")
    end = end or start
    return ({"start": start, "end": end, "content": content}, False) if start <= end else (None, False)


def run(workflow, level, texts, ask, pool=()):
    """{text: store()}; ask(task, prompts) returns the replies. Also {task: {text: reply}} to see where a workflow fails."""
    trace, open_texts = {}, list(dict.fromkeys(texts))
    results = {}

    def request(task, known=None):
        if not open_texts:
            return {}
        replies = ask(task, [prompt(level, task, t, known and known[t], pool) for t in open_texts])
        trace[task] = dict(zip(open_texts, replies))
        return {t: read(task, r) for t, r in trace[task].items()}

    def close(answers):
        """Entries without a time or without a usable answer need no further request."""
        for t in open_texts:
            if answers[t] in (NOTHING, None):
                results[t] = None, answers[t] is None
        open_texts[:] = [t for t in open_texts if t not in results]

    if level == "production":
        replies = ask(workflow, [prompt(level, workflow, t) for t in open_texts])
        return {t: benchmark.interpret("generate", t, r) for t, r in zip(open_texts, replies)}, {workflow: dict(zip(open_texts, replies))}
    if workflow in ("single", "chain"):
        answers = request(workflow)
        close(answers)
        return {**results, **{t: store(t, *answers[t].split(" ", 1)) if " " in answers[t] else (None, True) for t in open_texts}}, trace
    if workflow == "steps2":
        times = request("time")
        close(times)
    else:
        close(request("exists"))
        clocks = request("clock")
        close(clocks)
        halves = request("half", clocks)
        close(halves)
        times = {t: combine(clocks[t], halves[t]) for t in open_texts}
    contents = request("text", times)
    return {**results, **{t: store(t, times[t], contents[t]) for t in open_texts}}, trace


# --- phrases and cases ---------------------------------------------------------------------------

@functools.lru_cache(None)
def bigrams(text):
    text = re.sub(r"[\s\W]", "", re.sub(r"\d+", "0", text))
    return {text[i:i + 2] for i in range(len(text) - 1)}


def resembles(text, others):
    """Whether half of all character pairs of the two texts are in both. Sizes first, because comparing sets is slow."""
    grams = bigrams(text)
    size = len(grams)
    return any(len(other) <= 2 * size and size <= 2 * len(other) and 3 * len(grams & other) >= size + len(other) for other in others)


def scored_cases():
    """The benchmark and notations.jsonl. Nothing of it may be used for training or for choosing a setting."""
    extra = [json.loads(line) for line in (HERE.parent / "notations.jsonl").read_text(encoding="utf-8").splitlines()]
    return benchmark.load_cases() + [{"split": "notations", "category": e["kind"], **e} for e in extra]


def load(name):
    path = HERE / f"{name}.jsonl"
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []


def training(first=None):
    """phrases.jsonl, or its first lines, without the ones that resemble something a model is tested with."""
    tests = [bigrams(c["text"]) for c in scored_cases() + [case for name in TESTS for case in load(name)]]
    return [e for e in load("phrases")[:first] if not resembles(e["text"], tests)]


def as_case(entry, split="validation"):
    timed = entry["start"] is not None
    return {"split": split, "category": entry.get("theme", ""), "text": entry["text"], "times": [[entry["start"], entry["end"]]] if timed else None,
            "contents": [benchmark.tidy(entry["content"])] if timed else None}


def variants(case):
    """The case with another time, without its time and with another number in its place. A model that learned answers by
    heart, or guesses the time from the activity, fails here. The labels follow from the edit."""
    text, rng = case["text"], random.Random(case["text"])
    for content in case["contents"] or ():
        words = text.split(" ")
        # The time has to stand alone between spaces, so that something else can take its place.
        for i in range(len(words)):
            for j in range(i + 1, len(words) + 1):
                rest = words[:i] + words[j:]
                if rest and benchmark.tidy(" ".join(rest)) == content:
                    written, *times = rng.choice(CLOCKS)(rng)
                    place = lambda new: " ".join(words[:i] + [new] + words[j:])
                    return [{"split": "new time", "category": "", "text": place(written), "times": [times], "contents": [content]},
                            {"split": "no time", "category": "", "text": content, "times": None, "contents": None},
                            {"split": "other number", "category": "", "text": place(rng.choice(NUMBERS)), "times": None, "contents": None}]
    return []


def _at(hour, minute=0):
    return f"{hour:02d}:{minute:02d}"


def _halved(rng, form, minute=0, word=None):
    hour, half = rng.randint(1, 11), rng.choice(("오전", "오후"))
    time = _at(hour + 12 * (half == "오후"), minute)
    return form.format(half=(word or {}).get(half, half), hour=hour, minute=minute), time, time


def _range(rng):
    first = rng.randint(1, 8)
    last = first + rng.randint(1, 3)
    return f"오후 {first}시~{last}시", _at(first + 12), _at(last + 12)


def _digital(rng):
    hour, minute = rng.randint(13, 23), rng.choice((0, 10, 20, 30, 40, 50))
    return _at(hour, minute), _at(hour, minute), _at(hour, minute)


CLOCKS = (lambda r: _halved(r, "{half} {hour}시"), lambda r: _halved(r, "{half}{hour}시{minute}분", r.choice((10, 20, 40, 50))),
          lambda r: _halved(r, "{half} {hour}시반", 30), lambda r: _halved(r, "{hour}{half}", word={"오전": "am", "오후": "pm"}), _digital, _range)
NUMBERS = ("3시간", "2명", "40분간", "5층", "8월 3일", "7만원", "2주차", "4번째", "10km", "D-7", "3개", "12호")
