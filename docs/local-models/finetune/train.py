#!/usr/bin/env python3
"""Experiment: LoRA fine-tuning of a small text model for the two judgements the rules cannot make.

rules.py finds the candidates; the model answers 오전, 오후 or 아님 (not a time) for each; rules.py does the rest.
Usage: python3 train.py [--base MODEL] [--seeds 0 1 2] [--iters 300]
       python3 train.py --untuned                                      scores the base model on the same question
Needs a Mac with mlx-lm, or an NVIDIA GPU with the packages of train_cuda.py, which keeps the base model in 4 bits.
"""
import argparse
import collections
import json
import math
import random
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent), str(HERE)]
import benchmark
import phrases
import rules

WORK = benchmark.RAW / "finetune"
ANSWERS = ("오전", "오후", "아님")
PROMPT = ("달력 일정에서 < > 로 표시한 부분이 일정의 시각이면 오전인지 오후인지, 시각이 아니라 이름이나 수량이면 아님이라고 "
          "한 단어로만 답하라.\n")


def question(text, begin, end):
    return f"{PROMPT}{text[:begin]}< {text[begin:end]} >{text[end:]}"


def half_day(text, begin, end):
    parsed = rules.parse_span(text, begin, end)
    return parsed and ("오전" if parsed["start"] < "12:00" else "오후")


def load_rows():
    """(group, question, answer). Phrases of one activity or one fake expression share a group."""
    rows = []
    for line in (HERE / "ampm.jsonl").read_text(encoding="utf-8").splitlines():
        entry = json.loads(line)
        spans = rules.candidates(entry["text"])
        if len(spans) == 1:
            rows.append((entry["activity"], question(entry["text"], *spans[0]), entry["answer"]))
    scored = [phrases.benchmark_bigrams(case["text"]) for case in benchmark.load_cases()]
    for line in (HERE.parent / "classifier" / "training.jsonl").read_text(encoding="utf-8").splitlines():
        entry = json.loads(line)
        text = entry["text"]
        if phrases.resembles(text, scored):
            continue
        fakes = [m.span() for word in entry["fake"] for m in re.finditer(r"(?<![\d열])" + re.escape(word), text)]
        bare = rules.bare_hour(text)
        for begin, end in rules.candidates(text):
            if any(a < end and b > begin for a, b in fakes):
                rows.append((entry["fake"][0] + text[end:end + 3], question(text, begin, end), "아님"))
            # These phrases have no AM/PM answer, so bare hours are used only where the hour settles it.
            elif not entry["fake"] and (not bare or int(bare.split(":")[0]) <= 4) and (answer := half_day(text, begin, end)):
                rows.append((text, question(text, begin, end), answer))
    return rows


def write_data(rows):
    groups = sorted({group for group, *_ in rows})
    random.Random(0).shuffle(groups)
    held_out = set(groups[:len(groups) // 8])
    parts = {"train": [r for r in rows if r[0] not in held_out], "valid": [r for r in rows if r[0] in held_out]}
    (WORK / "data").mkdir(parents=True, exist_ok=True)
    for name, part in parts.items():
        random.Random(1).shuffle(part)
        (WORK / "data" / f"{name}.jsonl").write_text("".join(json.dumps({"messages": [
            {"role": "user", "content": q}, {"role": "assistant", "content": a}]}, ensure_ascii=False) + "\n"
            for _, q, a in part), encoding="utf-8")
        print(name, len(part), dict(collections.Counter(a for *_, a in part)))
    return parts["valid"]


def load_everyday():
    """(text, answer) of ordinary schedules, on which the cut is chosen; without those that resemble a case or a training phrase."""
    known = [case["text"] for case in benchmark.load_cases()]
    for path in (HERE / "ampm.jsonl", HERE.parent / "classifier" / "training.jsonl"):
        known += [json.loads(line)["text"] for line in path.read_text(encoding="utf-8").splitlines()]
    known = [phrases.benchmark_bigrams(text) for text in known]
    entries = [json.loads(line) for line in (HERE / "everyday.jsonl").read_text(encoding="utf-8").splitlines()]
    return [(e["text"], e["answer"]) for e in entries if not phrases.resembles(e["text"], known)]


def mlx_load(base, adapter=None):
    from mlx_lm import load
    return load(base, adapter_path=adapter and str(adapter))


def mlx_fit(base, data, adapter, seed, args):
    config = WORK / "lora.json"  # YAML reads JSON; the command line has no option for these
    config.write_text(json.dumps({
        "lora_parameters": {"rank": 8, "dropout": 0.0, "scale": args.scale},
        "lr_schedule": {"name": "cosine_decay", "warmup": args.iters // 10, "warmup_init": 1e-7,
                        "arguments": [args.rate, args.iters - args.iters // 10, args.rate / 20]}}))
    subprocess.run([sys.executable, "-m", "mlx_lm", "lora", "--model", base, "--train", "-c", config, "--data", data,
                    "--adapter-path", adapter, "--iters", str(args.iters), "--batch-size", str(args.batch),
                    "--num-layers", "16", "--mask-prompt", "--seed", str(seed),
                    "--steps-per-eval", "200", "--val-batches", "10", "--save-every", "10000"], check=True)
    return mlx_load(base, adapter)


def mlx_judge(model, tokenizer, questions, answers, batch=16):
    """{answer: log-probability} for each question, so that an untuned model cannot fail by wording."""
    import mlx.core as mx
    project = model.model.embed_tokens.as_linear if model.args.tie_word_embeddings else model.lm_head
    endings = [tokenizer.encode(answer, add_special_tokens=False) for answer in answers]
    prefixes = [list(tokenizer.apply_chat_template([{"role": "user", "content": q}], add_generation_prompt=True))
                for q in questions]
    order, results = sorted(range(len(questions)), key=lambda i: len(prefixes[i])), [None] * len(questions)
    for at in range(0, len(order), batch):
        part = order[at:at + batch]
        rows = [(len(prefixes[i]), prefixes[i] + tokens, tokens) for i in part for tokens in endings]
        width = max(len(row) for _, row, _ in rows)
        hidden = model.model(mx.array([row + [0] * (width - len(row)) for _, row, _ in rows]))  # padding follows the answer
        scores = []
        for n, (begin, _, tokens) in enumerate(rows):
            logits = project(hidden[n, begin - 1:begin - 1 + len(tokens)]).astype(mx.float32)
            logp = logits - mx.logsumexp(logits, axis=-1, keepdims=True)
            scores.append(mx.take_along_axis(logp, mx.array(tokens)[:, None], axis=-1).sum())
        for i, row in zip(part, mx.stack(scores).reshape(len(part), len(answers)).tolist()):
            results[i] = dict(zip(answers, row))
    return results


def judge_texts(judge, texts):
    """{text: [(span, {answer: log-probability})]} for every candidate of the rules."""
    spans = [(text, *span) for text in dict.fromkeys(texts) for span in rules.candidates(text)]
    judged = {text: [] for text in texts}
    for (text, *span), scores in zip(spans, judge([question(*s) for s in spans])):
        judged[text].append((span, scores))
    return judged


def confident(scores, cut):
    """(answer or None, its share of the probability of all answers); None when the share is below the cut."""
    best = max(scores, key=scores.get)
    share = 1 / sum(math.exp(score - scores[best]) for score in scores.values())
    return best if share >= cut else None, share


def decide_verified(text, judged, cut):
    """The rules decide, and the model changes their answer only from the cut on. With a cut of 0 the model always decides."""
    left = [(span, answer) for span, scores in judged if (answer := confident(scores, cut)[0]) != "아님"]
    return rules.parse_span(text, *left[0][0], left[0][1]) if len(left) == 1 else None


def decide_half_day(text, judged):
    """The rules alone decide what is a time, like the ampm strategy of benchmark.py."""
    if not rules.bare_hour(text):
        return rules.parse(text)
    return rules.parse(text, max(("오전", "오후"), key=judged[0][1].get))


def count_everyday(everyday, judged, cut):
    correct = 0
    for text, answer in everyday:
        found = decide_verified(text, judged[text], cut)
        correct += (("오전" if found["start"] < "12:00" else "오후") if found else "아님") == answer
    return correct


def choose_cut(everyday, judged):
    """The cut with the most correct everyday phrases. The highest one on ties, so that the rules stay in charge."""
    cuts = {confident(scores, 0)[1] for text, _ in everyday for _, scores in judged[text]} | {1.01}
    return max(cuts, key=lambda cut: (count_everyday(everyday, judged, cut), cut))


def evaluate(judge, valid, splits, name):
    chosen = [max(scores, key=scores.get) for scores in judge([q for _, q, _ in valid])]
    for label in ANSWERS:
        right = [answer == want for answer, (*_, want) in zip(chosen, valid) if want == label]
        print(f"  validation {label}: {sum(right)}/{len(right)}")
    everyday, cases = load_everyday(), [case for case in benchmark.load_cases() if case["split"] in splits]
    judged = judge_texts(judge, [text for text, _ in everyday] + [case["text"] for case in cases])
    (WORK / f"{name}.judged.json").write_text(json.dumps(judged, ensure_ascii=False), encoding="utf-8")
    cut = choose_cut(everyday, judged)
    print(f"  everyday: rules {count_everyday(everyday, judged, 1.01)}, model {count_everyday(everyday, judged, 0)}, "
          f"verified {count_everyday(everyday, judged, cut)} of {len(everyday)}, cut {cut:.4f}")
    report(cases, judged, cut)


def report(cases, judged, cut):
    ways = {"the rules decide, the model verifies": lambda *args: decide_verified(*args, cut),
            "the model decides AM or PM and rejects fakes": lambda *args: decide_verified(*args, 0),
            "the model only decides AM or PM": decide_half_day}
    for title, decide in ways.items():
        print(" ", title)
        for split, c in benchmark.summarize(cases, {case["text"]: decide(case["text"], judged[case["text"]]) for case in cases}).items():
            print(f"    {split:9} {c['correct']}/{c['total']} = {100 * c['correct'] / c['total']:.1f}%, "
                  f"harmful {c['wrong_time'] + c['wrong_text']}, kept {c['kept']}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--base", default="kakaocorp/kanana-1.5-2.1b-instruct-2505")
    parser.add_argument("--seeds", type=int, nargs="+", default=[0, 1, 2])
    parser.add_argument("--iters", type=int, default=300)
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--rate", type=float, default=2e-5)
    parser.add_argument("--scale", type=float, default=10, help="LoRA scale; 20 with a rate of 1e-4 made training collapse")
    parser.add_argument("--untuned", action="store_true")
    parser.add_argument("--reuse", action="store_true", help="score the adapters of an earlier run instead of training")
    parser.add_argument("--split", nargs="*", default=["real", "realistic", "ampm"],
                        help="scored cases; give none while choosing settings, so that only validation decides")
    args = parser.parse_args()
    if sys.platform == "darwin":
        load, fit, judge = mlx_load, mlx_fit, mlx_judge
    else:
        from train_cuda import load, fit, judge
    valid = write_data(load_rows())
    for seed in ["untuned"] if args.untuned else args.seeds:
        name = f"{args.base.rstrip('/').split('/')[-1]}-{seed}"
        print(args.base, seed if args.untuned else f"seed {seed}", flush=True)
        if args.untuned or args.reuse:
            model, tokenizer = load(args.base, None if args.untuned else WORK / name)
        else:
            model, tokenizer = fit(args.base, WORK / "data", WORK / name, seed, args)
        evaluate(lambda questions: judge(model, tokenizer, questions, ANSWERS), valid, args.split, name)
        del model


if __name__ == "__main__":
    main()
