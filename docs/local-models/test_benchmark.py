"""Run with: python3 -m unittest discover -s docs/local-models"""
import json
import math
import re
import sys
import unittest
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parent / "finetune"),
                str(Path(__file__).resolve().parent / "extractor")]
import benchmark
import workflows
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

    def check(self, expected):
        for text, answer in expected.items():
            with self.subTest(text):
                parsed = rules.parse(text)
                self.assertEqual(answer, parsed and (parsed["start"], parsed["end"], parsed["content"]))

    def test_one_side_of_a_range_shows_that_it_is_a_time(self):
        self.check({
            "구몬 10~12:30": ("10:00", "12:30", "구몬"),
            "9-2:30 단축근무": ("09:00", "14:30", "단축근무"),
            "물놀이 2:30 ~ 4": ("14:30", "16:00", "물놀이"),
            "직무교육(9:30-6)": ("09:30", "18:00", "직무교육"),
            "대청소 2시~4": ("14:00", "16:00", "대청소"),
            "독서실 1시반~5까지": ("13:30", "17:00", "독서실"),
            "마트 알바 10부터 3:30까지": ("10:00", "15:30", "마트 알바"),
        })

    def test_a_period_makes_a_bare_range_a_time(self):
        self.check({
            "오후 3~6 매장 정리": ("15:00", "18:00", "매장 정리"),
            "단지 소독 오전 9-11": ("09:00", "11:00", "단지 소독"),
            "오전10~2 바자회": ("10:00", "14:00", "바자회"),
            "저녁 7~9에 탁구": ("19:00", "21:00", "탁구"),
            "줌 수업 3-5pm": ("15:00", "17:00", "줌 수업"),
            "줌 수업 11-1pm": ("11:00", "13:00", "줌 수업"),
        })
        self.assertIsNone(rules.bare_hour("줌 수업 3-5pm"))

    def test_other_number_ranges_are_not_times(self):
        self.check(dict.fromkeys((
            "단어장 3~6", "휴가 12/3~12/6", "제주도 3~6일", "저녁 3~4인분 포장", "점심 2-3명 예약", "오후 2~3시간 산책",
            "아침 1-2 교시 결강", "201-10 택배", "저녁 3-2반 모임")))
        self.check({
            "10:30 - 2층 상담실": ("10:30", "10:30", "2층 상담실"),
            "3-1 10:30 참관수업": ("10:30", "10:30", "3-1 참관수업"),
        })

    def test_half_past_is_not_the_start_of_the_next_word(self):
        self.check({
            "오후5시 반죽기 수리": ("17:00", "17:00", "반죽기 수리"),
            "2시 반려견 미용": ("14:00", "14:00", "반려견 미용"),
            "11시 반대표 티타임": ("11:00", "11:00", "반대표 티타임"),
            "2시반죽 체험": ("14:00", "14:00", "반죽 체험"),
            "2시 반 미용": ("14:30", "14:30", "미용"),
            "2시 반에 미용": ("14:30", "14:30", "미용"),
            "미용 2시 반까지": ("14:30", "14:30", "미용"),
            "2시반미용": ("14:30", "14:30", "미용"),
        })

    def test_a_native_hour_may_be_attached_to_a_word(self):
        self.check({
            "기사님방문오후세시": ("15:00", "15:00", "기사님방문"),
            "한의원두시반": ("14:30", "14:30", "한의원"),
            "저녁일곱시 회식": ("19:00", "19:00", "회식"),
            "치과다섯시에 예약": ("17:00", "17:00", "치과 예약"),
        })
        self.check(dict.fromkeys((
            "서류 필요한시점 확인", "진열시 주의", "민지네 시 낭송", "동네시장 장보기", "만두시식", "검진 예약한시")))

    def test_names_that_contain_an_hour(self):
        self.check(dict.fromkeys((
            "대전 0시축제", "0시 축제 구경", "두시탈출 컬투쇼 사연", "6시내고향 방송", "정오의 희망곡", "성경책 정오표 출력")))
        self.check({"6시 내고향집 도착": ("18:00", "18:00", "내고향집 도착")})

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
        text = "9시뉴스 촬영, 치과 3시"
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

    def test_everyday_phrases_have_at_most_one_candidate_and_do_not_resemble_a_case(self):
        everyday = train.load_everyday()
        self.assertGreater(len(everyday), 250)
        self.assertEqual({"오전", "오후", "아님"}, {answer for _, answer in everyday})
        for text, _ in everyday:
            self.assertLessEqual(len(rules.candidates(text)), 1, text)


class WorkflowTest(unittest.TestCase):
    """extractor/: a model answers with the time and the text without it, in one or several requests."""

    def entries(self):
        return workflows.load_phrases() + workflows.SHOTS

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
        for e in self.entries():
            self.assertFalse(workflows.resembles(e["text"], scored), e)
            self.assertEqual(1, len({e["start"] is None, e["end"] is None, e["content"] is None}), e)
            if e["start"]:
                self.assertEqual((self.answer(e), False), workflows.store(e["text"], workflows.pair(e["start"], e["end"]), e["content"]), e)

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
