"""Run with: python3 -m unittest discover -s docs/local-models"""
import json
import re
import sys
import unittest
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parent / "extractor")]
import benchmark
import workflows


def case(text, times=None, contents=None):
    return {"split": "dev", "category": "x", "text": text, "times": times, "contents": contents}


def answer(start, end, content, **changes):
    return json.dumps({"result": True, "hasTime": True, "startDateTime": f"2025-01-15T{start}:00",
                       "endDateTime": f"2025-01-15T{end}:00", "content": content, **changes}, ensure_ascii=False)


class CasesTest(unittest.TestCase):
    def setUp(self):
        self.cases = benchmark.load_cases()

    def test_cases_are_unique_and_well_formed(self):
        texts = [re.sub(r"\s", "", c["text"]) for c in self.cases]
        self.assertEqual(len(texts), len(set(texts)))
        for c in self.cases:
            with self.subTest(c["text"]):
                self.assertIn(c["split"], benchmark.SPLITS)
                self.assertEqual(c["times"] is None, c.get("contents") is None)
                for start, end in c["times"] or []:
                    self.assertRegex(start + end, r"^([01]\d|2[0-3]):[0-5]\d([01]\d|2[0-3]):[0-5]\d$")
                    self.assertLessEqual(start, end)

    def test_expected_contents_only_delete_from_the_original(self):
        for c in self.cases:
            for content in c.get("contents") or []:
                self.assertFalse(benchmark.is_altered(c["text"], content), c["text"])
                self.assertEqual(benchmark.tidy(content), content)

    def test_no_case_is_an_example_in_the_prompt(self):
        prompt = benchmark.production_prompt()
        examples = {re.sub(r"\s", "", e) for e in re.findall(r'^"([^"]+)" →', prompt, re.M)}
        self.assertEqual(prompt.count("→ {"), len(examples))
        self.assertGreater(len(examples), 10)
        self.assertEqual([], [c["text"] for c in self.cases if re.sub(r"\s", "", c["text"]) in examples])

    def test_quick_cases_cover_every_dev_category_and_nothing_else(self):
        quick = benchmark.quick_cases(self.cases)
        self.assertEqual(30, len(quick))
        self.assertEqual({"dev"}, {c["split"] for c in quick})
        self.assertEqual({c["category"] for c in self.cases if c["split"] == "dev"}, {c["category"] for c in quick})


class JudgeTest(unittest.TestCase):
    CASE = case("병원 2시", [["14:00", "14:00"]], ["병원"])

    def outcome(self, reply, c=CASE):
        return benchmark.judge(c, benchmark.interpret("generate", c["text"], reply)[0])

    def test_outcomes(self):
        self.assertEqual("correct", self.outcome(answer("14:00", "14:00", "병원")))
        self.assertEqual("wrong_time", self.outcome(answer("02:00", "02:00", "병원")))
        self.assertEqual("wrong_text", self.outcome(answer("14:00", "14:00", "병원 진료")))
        self.assertEqual("kept", self.outcome(answer("14:00", "14:00", "병원", hasTime=False)))

    def test_empty_content_shows_the_original(self):
        self.assertEqual("wrong_text", self.outcome(answer("14:00", "14:00", "")))

    def test_the_app_rejects_other_dates_and_reversed_ranges(self):
        other_day = answer("14:00", "14:00", "병원").replace("2025-01-15", "2025-01-16")
        self.assertEqual("kept", self.outcome(other_day))
        self.assertEqual("kept", self.outcome(answer("14:00", "13:00", "병원")))

    def test_text_without_time_must_stay_unchanged(self):
        c = case("3층 카페")
        self.assertEqual("wrong_time", self.outcome(answer("15:00", "15:00", "카페"), c))
        self.assertEqual("correct", self.outcome('{"result":false,"hasTime":false}', c))

    def test_unusable_answers_are_counted(self):
        for reply in ("", "모르겠습니다", '{"time": 1}', answer("99:00", "99:00", "병원")):
            self.assertEqual((None, True), benchmark.interpret("generate", "병원 2시", reply))

    def test_answer_after_thinking_wins(self):
        reply = f"<think>{answer('02:00', '02:00', 'x')}</think>```json\n{answer('14:00', '14:00', '병원')}\n```"
        self.assertEqual("correct", self.outcome(reply))

    def test_altered_means_not_a_deletion(self):
        self.assertFalse(benchmark.is_altered("회의(3시, 본관)", "회의 (본관)"))
        self.assertTrue(benchmark.is_altered("회의 3시", "회의실"))


class WorkflowTest(unittest.TestCase):
    """extractor/: a model answers with the time and the text without it, in one or several requests."""

    def entries(self):
        return workflows.load("phrases") + workflows.load("validation") + workflows.SHOTS

    def answer(self, entry):
        """What the app stores when every request is answered correctly."""
        return entry["start"] and {k: entry[k] for k in ("start", "end", "content")}

    def test_every_workflow_reaches_the_label_with_correct_answers(self):
        entries = {e["text"]: e for e in self.entries()}
        for name in workflows.WORKFLOWS:
            asked = []

            def ask(task, chats):
                texts = [re.fullmatch(r"일정: (.*?)(?:\n시각: [\d:~]+)?", chat[-1]["content"], re.S)[1] for chat in chats]
                asked.append((task, len(texts)))
                return [workflows.expected(task, entries[t]) for t in texts]

            stored, _ = workflows.run(name, "label", list(entries), ask)
            self.assertEqual({t: (self.answer(e), False) for t, e in entries.items()}, stored, name)
            self.assertEqual([task for task, _ in asked], list(workflows.WORKFLOWS[name]))
            timed = sum(e["start"] is not None for e in entries.values())
            self.assertEqual([len(entries)] + [timed] * (len(asked) - 1), [n for _, n in asked])  # no needless requests

    def test_no_request_without_entries(self):
        def ask(task, chats):
            self.assertTrue(chats, task)
            return ["?"] * len(chats)

        for name in workflows.WORKFLOWS:
            stored, _ = workflows.run(name, "label", ["치과 3시"], ask)
            self.assertEqual({"치과 3시": (None, True)}, stored)

    def test_untuned_models_are_read_leniently(self):
        for task, reply, answer in (
                ("single", "일정: 치과 3시\n답: 15:00 치과\n\n일정: 더", "15:00 치과"), ("single", '"9:00 ~ 14:30, 매장 정리"', "09:00~14:30 매장 정리"),
                ("single", "치과 15:00", None), ("single", "15:00", None), ("exists", "없음.", "없음"), ("exists", "네", None),
                ("clock", "시각: 3:00", "3:00"), ("clock", "3시", None), ("half", "오전 ~ 오후입니다", "오전~오후"), ("time", "25:00", None),
                ("chain", "있음\n9:00~2:30\n오전~오후\n매장 정리", "09:00~14:30 매장 정리"), ("chain", "있음\n9:00", None), ("text", "", None)):
            self.assertEqual(answer, workflows.read(task, reply), (task, reply))

    def test_twelve_hour_clock(self):
        for clock, half, time in (("12:00", "오전", "00:00"), ("12:30", "오후", "12:30"), ("1:00", "오후", "13:00"), ("9:00~2:30", "오전~오후", "09:00~14:30"),
                                  ("2:00~4:00", "오후", "14:00~16:00"), ("15:00", "오후", "15:00")):
            self.assertEqual(time, workflows.combine(clock, half))

    def test_invented_text_and_reversed_ranges_leave_the_entry_alone(self):
        self.assertEqual((None, True), workflows.store("치과 3시", "15:00", "치과 예약"))
        self.assertEqual((None, False), workflows.store("회의 18시~10시", "18:00~10:00", "회의"))

    def test_phrases_only_delete_and_none_resembles_a_scored_case(self):
        texts = [re.sub(r"\s", "", e["text"]) for e in self.entries()]
        self.assertEqual(len(texts), len(set(texts)))
        scored = [workflows.bigrams(case["text"]) for case in workflows.scored_cases()]
        for e in workflows.training() + workflows.load("validation") + workflows.SHOTS:
            self.assertFalse(workflows.resembles(e["text"], scored), e)
        for e in self.entries():
            self.assertEqual(1, len({e["start"] is None, e["end"] is None, e["content"] is None}), e)
            if e["start"]:
                self.assertEqual((self.answer(e), False), workflows.store(e["text"], workflows.pair(e["start"], e["end"]), e["content"]), e)

    def test_nothing_that_resembles_a_test_is_used_for_training(self):
        tests = [workflows.bigrams(case["text"]) for name in workflows.TESTS for case in workflows.load(name)]
        self.assertFalse([e for e in workflows.training() + workflows.SHOTS if workflows.resembles(e["text"], tests)])

    def test_new_cases_are_unique_and_only_delete(self):
        for name in workflows.TESTS:
            cases = workflows.load(name)
            self.assertEqual(len(cases), len({re.sub(r"\s", "", c["text"]) for c in cases}), name)
            for c in cases:
                self.assertLessEqual(len(c["text"]), 50)
                for start, end in c["times"] or ():
                    self.assertRegex(f"{start} {end}", r"^([01]\d|2[0-3]):[0-5]\d ([01]\d|2[0-3]):[0-5]\d$", name)
                    self.assertLessEqual(start, end, name)
                self.assertFalse(any(benchmark.is_altered(c["text"], content) for content in c.get("contents") or ()), name)

    def test_variants_change_the_time_and_nothing_else(self):
        for text, content in (("장모님 7시 저녁 약속", "장모님 저녁 약속"), ("도배 견적 오전 10시 ~ 1시", "도배 견적"), ("14:00 1:1 면담", "1:1 면담")):
            new, none, number = workflows.variants(case(text, [["19:00", "19:00"]], [content]))
            self.assertEqual((content, None), (none["text"], none["times"]))
            self.assertIsNone(number["times"])
            (start, end), words = new["times"][0], set(content.split())
            self.assertLessEqual(start, end)
            self.assertLessEqual(words, set(new["text"].split()))
            self.assertLessEqual(words, set(number["text"].split()))
        self.assertEqual([], workflows.variants(case("야식타임10시반", [["22:30", "22:30"]], ["야식타임"])))  # nothing to swap
        self.assertEqual([], workflows.variants(case("3층 카페")))

    def test_prompts_show_no_scored_case(self):
        cases = {re.sub(r"\s", "", case["text"]) for case in workflows.scored_cases()}
        for task in workflows.TASKS:
            for message in workflows.prompt("shots", task, "x"):
                self.assertNotIn(re.sub(r"\s|일정:|시각:.*", "", message["content"]), cases)


class ReportTest(unittest.TestCase):
    def test_committed_report_matches_the_results(self):
        entries = json.loads(benchmark.RESULTS.read_text(encoding="utf-8"))
        self.assertEqual(benchmark.render_report(entries), benchmark.REPORT.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
