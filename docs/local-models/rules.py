"""Rule-based time parser: the baseline without a model, and the part every strategy but "generate" leaves to code."""
import re

NATIVE_HOURS = {"한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9,
                "열": 10, "열한": 11, "열두": 12}
SINO_MINUTES = {"오": 5, "십": 10, "십오": 15, "이십": 20, "이십오": 25, "삼십": 30, "삼십오": 35, "사십": 40,
                "사십오": 45, "오십": 50, "오십오": 55}


# Words that only start like a time: 3시리즈, 5시즌, 6시그마, 두시간, 한시적, 세시풍속.
NOT_A_TIME = r"(?!간|리즈|즌|그마|름|적[^\s]|적\s|풍속|라도|바삐)"


def _any(words):
    return "|".join(sorted(words, key=len, reverse=True))


TIME = re.compile(rf"""
(?:(?P<period>오전|오후|새벽|아침|점심|낮|저녁|밤|[aApP][mM])\s*)?
(?:
  (?<![\d:.])(?P<clock_h>\d{{1,2}}):(?P<clock_m>[0-5]\d)(?![\d:])
    (?:\s*(?:분|시(?!간)))?(?:\s*(?P<clock_period>[aApP][mM])(?![A-Za-z]))?
  | (?:(?<![\d:.])(?P<hour>\d{{1,2}}) | (?<![가-힣])(?P<native>{_any(NATIVE_HOURS)}))
    \s*시{NOT_A_TIME}
    (?:(?P<bare_minute>[0-5]\d)(?![\d:가-힣]) | \s*(?:(?P<minute>\d{{1,2}})\s*분 | (?P<sino>{_any(SINO_MINUTES)})\s*분 | (?P<half>반)(?!찬|장|차|상회|지|납|품)))?
  | (?<![\d:/.\-])(?P<range_h>\d{{1,2}})(?=\s*[~\-–]\s*\d{{1,2}}\s*시(?!간))
  | (?<![\d:/.\-])(?P<en_h>\d{{1,2}})\s*(?P<en_period>[aApP][mM])(?![A-Za-z])
  | (?<![가-힣])(?P<word>정오|자정)
)""", re.X)
RANGE_SEPARATOR = re.compile(r"\s*(?:~|-|–|부터|에서)\s*")
MORNING_ACTIVITY = re.compile("조깅|등산|산책|기상|골프|티업|일출|공항|첫차|낚시")
EVENING_ACTIVITY = re.compile("저녁|회식|치맥|맥주|야식|뒤풀이|뒷풀이|퇴근|야구|콘서트|공연")
PARTICLE = re.compile(
    r"\s*(?:정각|사이|넘어서|이후|이전|전|정도|쯤|경|께|즈음)*"
    r"(?:에서|에는|에만|에|부터는|부터|까지는|까지|으로|로|라서|이라서|이래|래|이에요|예요|에요|임|이고|은|는)?"
    r"(?=$|[\s,.!?:;/|)\]】>~\-])")
# Spelling alone shows these are not times: 1 시험, 2시안 확정, 5 시승, 제2시민회관.
WORD_AFTER_HOUR = re.compile(
    r"험|승(?!마|단|급)|민회|민공|민의|민상|즌|리즈|계줄|트커버|스템|나리오|뮬"
    r"|안(?=$|[\s,)/~]|으로|을|를|은|이 |확정|검토|비교|선택|수정|전달)")
WORD_AFTER_SPACED_HOUR = re.compile(r"(?!에|부터|까지|쯤|반|정각|경|로|이후|이전|전|간|정도|즈음)[가-힣]")
OPENING, CLOSING = "([【<", ")]】>"


def parse(text, half_day=None):
    """Return {"start", "end", "content"}, or None when the text must stay unchanged.

    half_day ("오전" or "오후") decides a bare hour instead of the built-in default."""
    matches = _times(text)
    return parse_span(text, matches[0].start(), matches[-1].end(), half_day) if matches else None


def candidates(text):
    """(begin, end) of everything that looks like a time; a range counts as one."""
    groups = []
    for m in _times(text):
        if groups and len(groups[-1]) == 1 and RANGE_SEPARATOR.fullmatch(text[groups[-1][0].end():m.start()]):
            groups[-1].append(m)
        else:
            groups.append([m])
    return [(group[0].start(), group[-1].end()) for group in groups]


def bare_hour(text):
    """The start time as "7:30" when only its context can tell AM from PM, otherwise None."""
    if parse(text) is None:
        return None
    hour, minute, period = _clock(_times(text)[0])
    return f"{hour}:{minute:02d}" if not period and 1 <= hour <= 11 else None


def parse_span(text, begin, end, half_day=None):
    """Like parse, but only times inside text[begin:end] count and the whole span is removed."""
    matches = _times(text, begin, end)
    if not 1 <= len(matches) <= 2:
        return None
    context = text[:begin] + " " + text[end:]
    start = finish = _minutes(matches[0], context, half_day)
    if start is None:
        return None
    if len(matches) == 2:
        if not RANGE_SEPARATOR.fullmatch(text[matches[0].end():matches[1].start()]):
            return None
        finish = _minutes(matches[1], context, half_day)
        first, second = _clock(matches[0]), _clock(matches[1])
        # "11시~1시", "오후 2시~3시": a bare end hour takes the first reading after the start.
        if finish is not None and not second[2] and second[0] <= 12 and (first[0] <= 12 or first[2]):
            half_day = second[0] % 12 * 60 + second[1]
            finish = min((m for m in (half_day, half_day + 720) if m > start), default=None)
        if finish is None or finish < start:
            return None
    return {"start": _format(start), "end": _format(finish), "content": remove(text, begin, end)}


def remove(text, begin, end):
    """Cut text[begin:end] together with its particle, empty brackets and dangling punctuation."""
    before = re.sub(r"(?<![가-힣])(?:대략|약)\s*$", "", text[:begin])
    after = text[end:]
    particle = PARTICLE.match(after)
    after = after[particle.end():] if particle else after
    left, right = before.rstrip(" \t"), after.lstrip(" \t")
    gap = len(left) < len(before) or len(right) < len(after)
    right, left = re.sub(r"^~\s*", "", right), re.sub(r"\s*~$", "", left)
    if left and right and left[-1] in OPENING and right[0] in CLOSING:
        left, right, gap = left[:-1].rstrip(" \t"), right[1:].lstrip(" \t"), True
    elif right and right[0] in CLOSING and not any(c in left for c in OPENING):
        right = right[1:].lstrip()
    punctuation = r"[,:;/|@\-→.]+"
    at_start = not left or left[-1] in OPENING + "\n"
    at_end = not right or right[0] in CLOSING + "\n!"
    if at_start:
        right = re.sub(rf"^\s*{punctuation}\s*", "", right)
    if at_end:
        left = re.sub(rf"\s*{punctuation}\s*$", "", left)
    if not at_start and not at_end and re.search(r"[,/|\-]$", left) and re.match(r"[,/|\-]", right):
        left = re.sub(r"\s*[,/|\-]$", "", left)
        gap = right[0] not in ",/"
    joint = gap and left and right and left[-1] not in OPENING + "\n" and right[0] not in CLOSING + "\n,!"
    joined = left + (" " if joint else "") + right
    return re.sub(r"\n\s*\n", "\n", re.sub(r"[ \t]+", " ", joined)).strip()


def _clock(m):
    period = (m["period"] or m["en_period"] or m["clock_period"] or "").lower()
    if m["word"]:
        return (12 if m["word"] == "정오" else 0), 0, "word"
    if m["clock_h"]:
        return int(m["clock_h"]), int(m["clock_m"]), period
    digits = m["hour"] or m["range_h"] or m["en_h"]
    hour = int(digits) if digits else NATIVE_HOURS[m["native"]]
    digits = m["minute"] or m["bare_minute"]
    minute = int(digits) if digits else SINO_MINUTES[m["sino"]] if m["sino"] else 30 if m["half"] else 0
    return hour, minute, period


def _times(text, begin=0, end=None):
    return [m for m in TIME.finditer(text, begin, len(text) if end is None else end) if _is_clock_time(m)]


def _is_clock_time(m):
    hour, minute, _ = _clock(m)
    return hour < 24 and minute < 60 and not _is_word(m)


def _is_word(m):
    before, after = m.string[:m.start()], m.string[m.end():]
    found = re.search(r"\d(\s*)시$", m[0])
    return bool(found) and bool(
        re.search(r"(?:^|\s)제\s*$", before) or WORD_AFTER_HOUR.match(after)
        or found[1] and WORD_AFTER_SPACED_HOUR.match(after))


def _minutes(m, context, half_day=None):
    """Minutes since midnight, or None when the period contradicts the hour ("오전 14시")."""
    hour, minute, period = _clock(m)
    if period in ("오전", "새벽", "아침", "am"):
        return None if hour > 12 else hour % 12 * 60 + minute
    if period in ("낮", "점심") and hour in (10, 11):
        return hour * 60 + minute
    if period in ("오후", "저녁", "낮", "점심", "pm"):
        return None if hour == 0 else (hour if hour >= 12 else hour + 12) * 60 + minute
    if period == "밤":
        return (0 if hour == 12 else hour + 12 if 6 <= hour < 12 else hour) * 60 + minute
    if period == "word" or hour == 0 or hour >= 12:
        return hour * 60 + minute
    if half_day:
        return (hour + 12 if half_day == "오후" else hour) * 60 + minute
    if hour <= 6:
        return (hour if hour >= 4 and MORNING_ACTIVITY.search(context) else hour + 12) * 60 + minute
    return (hour + 12 if hour <= 9 and EVENING_ACTIVITY.search(context) else hour) * 60 + minute


def _format(minutes):
    return f"{minutes // 60:02d}:{minutes % 60:02d}"
