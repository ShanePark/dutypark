"""Run with: python3 -m unittest discover -s docs/local-models"""
import json
import math
import re
import sys
import unittest
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parent / "finetune")]
import benchmark
import rules
import train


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

    def test_no_case_is_an_example_in_a_prompt(self):
        prompts = benchmark.production_prompt() + benchmark.EXTRACT_PROMPT + benchmark.AMPM_PROMPT
        examples = {re.sub(r"\s", "", e) for e in re.findall(r'^"([^"]+)" (?:[\d:]+ )?(?:→|->)', prompts, re.M)}
        self.assertGreater(len(examples), 15)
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

    def test_extract_uses_only_the_copied_span(self):
        text = "2층 병원 2시쯤 3명"
        self.assertEqual({"start": "14:00", "end": "14:00", "content": "2층 병원 3명"},
                         benchmark.interpret("extract", text, '{"time":"2시"}')[0])
        self.assertEqual("2층 병원 3명", benchmark.interpret("extract", text, '{"time":"2 시"}')[0]["content"])
        self.assertEqual((None, False), benchmark.interpret("extract", text, '{"time":null}'))
        self.assertEqual((None, True), benchmark.interpret("extract", text, '{"time":"오후 2시"}'))

    def test_ampm_asks_only_about_bare_hours(self):
        for text in ("치과 오후 3시", "치과 15시", "치과 12시", "3층 카페", "치과 3시, 병원 5시"):
            self.assertIsNone(benchmark.build_prompt("ampm", text), text)
        self.assertTrue(benchmark.build_prompt("ampm", "동창 모임 7시 반").endswith('"동창 모임 7시 반" 7:30 ->'))

    def test_ampm_answer_replaces_the_default(self):
        ask = lambda text, reply: benchmark.interpret("ampm", text, reply)
        self.assertEqual(({"start": "19:30", "end": "19:30", "content": "동창 모임"}, False), ask("동창 모임 7시 반", "오후"))
        self.assertEqual(({"start": "07:30", "end": "07:30", "content": "동창 모임"}, True), ask("동창 모임 7시 반", "글쎄요"))
        self.assertEqual(("11:00", "13:00"), tuple(ask("체험 11시~1시", "오전")[0][k] for k in ("start", "end")))
        self.assertEqual("15:00", ask("치과 오후 3시", None)[0]["start"])

    def test_altered_means_not_a_deletion(self):
        self.assertFalse(benchmark.is_altered("회의(3시, 본관)", "회의 (본관)"))
        self.assertTrue(benchmark.is_altered("회의 3시", "회의실"))


class RulesTest(unittest.TestCase):
    def test_dev_cases(self):
        """Tune the rules on dev only; the holdout score belongs in RESULTS.md, not in a test."""
        for c in benchmark.load_cases():
            if c["split"] == "dev":
                with self.subTest(c["text"]):
                    self.assertEqual("correct", benchmark.judge(c, rules.parse(c["text"])))


    def test_words_that_only_look_like_a_time(self):
        for text in ("영어 1 시험", "로고 2시안 확정", "신차 5 시승", "제2시민회관 공연"):
            self.assertIsNone(rules.parse(text), text)
        self.assertEqual("14:00", rules.parse("치과 2 시")["start"])

    def test_candidates_join_a_range(self):
        text = "5시리즈 출고 2시~4시, 뒤풀이 7시"
        self.assertEqual(["2시~4시", "7시"], [text[a:b] for a, b in rules.candidates(text)])


class VerifyTest(unittest.TestCase):
    """finetune/train.py: the rules decide, the model changes their answer only when it is confident."""

    @staticmethod
    def judged(text, *probabilities):
        return [(span, {a: math.log(p) for a, p in zip(train.ANSWERS, row)})
                for span, row in zip(rules.candidates(text), probabilities, strict=True)]

    def start(self, text, cut, *probabilities):
        found = train.decide_verified(text, self.judged(text, *probabilities), cut)
        return found and found["start"]

    def test_only_a_confident_model_changes_am_or_pm(self):
        self.assertEqual("07:00", self.start("동창 모임 7시", .9, (.2, .7, .1)))
        self.assertEqual("19:00", self.start("동창 모임 7시", .9, (.03, .95, .02)))
        self.assertEqual("15:00", self.start("치과 오후 3시", .9, (.98, .01, .01)))

    def test_only_a_confident_model_rejects_a_time(self):
        self.assertEqual("15:00", self.start("치과 3시", .9, (.1, .1, .8)))
        self.assertIsNone(self.start("치과 3시", .9, (.02, .03, .95)))

    def test_rejecting_a_fake_leaves_the_other_time(self):
        text = "6시내고향 촬영, 치과 3시"
        self.assertIsNone(self.start(text, .9, (.2, .2, .6), (.1, .8, .1)))
        self.assertEqual("15:00", self.start(text, .9, (.02, .02, .96), (.1, .8, .1)))

    def test_a_cut_above_one_leaves_everything_to_the_rules(self):
        for c in benchmark.load_cases():
            judged = [(span, {"오전": 0., "오후": -9., "아님": -9.}) for span in rules.candidates(c["text"])]
            self.assertEqual(rules.parse(c["text"]), train.decide_verified(c["text"], judged, 1.1), c["text"])

    def test_the_cut_with_most_correct_phrases_wins_and_ties_go_to_the_rules(self):
        phrases = [("동창 모임 7시", "오후", (.04, .95, .01)), ("치과 3시", "오후", (.8, .1, .1)), ("회의 2시", "오후", (.1, .8, .1))]
        judged = {text: self.judged(text, p) for text, _, p in phrases}
        self.assertAlmostEqual(.95, train.choose_cut([(text, answer) for text, answer, _ in phrases], judged))
        self.assertGreater(train.choose_cut([("치과 3시", "오후")], judged), 1)

    def test_everyday_phrases_have_one_candidate_and_do_not_resemble_a_case(self):
        everyday = train.load_everyday()
        self.assertGreater(len(everyday), 250)
        self.assertEqual({"오전", "오후", "아님"}, {answer for _, answer in everyday})
        for text, _ in everyday:
            self.assertEqual(1, len(rules.candidates(text)), text)


class ReportTest(unittest.TestCase):
    def test_committed_report_matches_the_results(self):
        entries = json.loads(benchmark.RESULTS.read_text(encoding="utf-8"))
        self.assertEqual(benchmark.render_report(entries), benchmark.REPORT.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
