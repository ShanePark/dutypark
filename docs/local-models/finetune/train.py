#!/usr/bin/env python3
"""Experiment: LoRA fine-tuning of a small text model for the two judgements the rules cannot make.

rules.py finds the candidates; the model answers 오전, 오후 or 아님 (not a time) for each; rules.py does the rest.
Usage: python3 train.py [--base MODEL] [--seeds 0 1 2] [--iters 300]    Needs a Mac with mlx-lm.
       python3 train.py --untuned                                      scores the base model on the same question
"""
import argparse
import collections
import json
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


def judge_all(model, tokenizer, questions, batch=16):
    """ANSWERS from likeliest to least likely for each question, so that an untuned model cannot fail by wording."""
    import mlx.core as mx
    project = model.model.embed_tokens.as_linear if model.args.tie_word_embeddings else model.lm_head
    answers = [tokenizer.encode(answer, add_special_tokens=False) for answer in ANSWERS]
    prefixes = [list(tokenizer.apply_chat_template([{"role": "user", "content": q}], add_generation_prompt=True))
                for q in questions]
    order, results = sorted(range(len(questions)), key=lambda i: len(prefixes[i])), [None] * len(questions)
    for at in range(0, len(order), batch):
        part = order[at:at + batch]
        rows = [(len(prefixes[i]), prefixes[i] + tokens, tokens) for i in part for tokens in answers]
        width = max(len(row) for _, row, _ in rows)
        hidden = model.model(mx.array([row + [0] * (width - len(row)) for _, row, _ in rows]))  # padding follows the answer
        scores = []
        for n, (begin, _, tokens) in enumerate(rows):
            logits = project(hidden[n, begin - 1:begin - 1 + len(tokens)]).astype(mx.float32)
            logp = logits - mx.logsumexp(logits, axis=-1, keepdims=True)
            scores.append(mx.take_along_axis(logp, mx.array(tokens)[:, None], axis=-1).sum())
        scores = mx.stack(scores).reshape(len(part), len(ANSWERS))
        for i, ranked in zip(part, mx.argsort(-scores, axis=1).tolist()):
            results[i] = [ANSWERS[n] for n in ranked]
    return results


def evaluate(model, tokenizer, valid, splits):
    answers = judge_all(model, tokenizer, [q for _, q, _ in valid])
    for label in ANSWERS:
        chosen = [a[0] == want for a, (*_, want) in zip(answers, valid) if want == label]
        print(f"  validation {label}: {sum(chosen)}/{len(chosen)}")
    if not splits:
        return
    cases = [case for case in benchmark.load_cases() if case["split"] in splits]
    spans = [(case["text"], *span) for case in cases for span in rules.candidates(case["text"])]
    judged = collections.defaultdict(list)
    for (text, *span), ranked in zip(spans, judge_all(model, tokenizer, [question(*s) for s in spans])):
        judged[text].append((span, ranked))
    for title, decide in (("decides AM or PM and rejects fakes", decide_all), ("only decides AM or PM", decide_half_day)):
        print(" ", title)
        for split, c in benchmark.summarize(cases, {case["text"]: decide(case["text"], judged[case["text"]]) for case in cases}).items():
            print(f"    {split:9} {c['correct']}/{c['total']} = {100 * c['correct'] / c['total']:.1f}%, "
                  f"harmful {c['wrong_time'] + c['wrong_text']}, kept {c['kept']}", flush=True)


def decide_all(text, judged):
    found = [(span, ranked[0]) for span, ranked in judged if ranked[0] != "아님"]
    return rules.parse_span(text, *found[0][0], found[0][1]) if len(found) == 1 else None


def decide_half_day(text, judged):
    """The rules alone decide what is a time, like the ampm strategy of benchmark.py."""
    if not rules.bare_hour(text):
        return rules.parse(text)
    return rules.parse(text, next(answer for answer in judged[0][1] if answer != "아님"))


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
    from mlx_lm import load
    valid = write_data(load_rows())
    if args.untuned:
        print(args.base, "untuned")
        evaluate(*load(args.base), valid, args.split)
        return
    config = WORK / "lora.json"  # YAML reads JSON; the command line has no option for these
    config.write_text(json.dumps({
        "lora_parameters": {"rank": 8, "dropout": 0.0, "scale": args.scale},
        "lr_schedule": {"name": "cosine_decay", "warmup": args.iters // 10, "warmup_init": 1e-7,
                        "arguments": [args.rate, args.iters - args.iters // 10, args.rate / 20]}}))
    for seed in args.seeds:
        adapter = WORK / f"{args.base.split('/')[-1]}-{seed}"
        if not args.reuse:
            subprocess.run([sys.executable, "-m", "mlx_lm", "lora", "--model", args.base, "--train", "-c", config, "--data", WORK / "data",
                            "--adapter-path", adapter, "--iters", str(args.iters), "--batch-size", str(args.batch),
                            "--num-layers", "16", "--mask-prompt", "--seed", str(seed),
                            "--steps-per-eval", "200", "--val-batches", "10", "--save-every", "10000"], check=True)
        print(args.base, "seed", seed)
        evaluate(*load(args.base, adapter_path=str(adapter)), valid, args.split)


if __name__ == "__main__":
    main()
