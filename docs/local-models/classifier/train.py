#!/usr/bin/env python3
"""Experiment: fine-tune a small Korean encoder to tell real times from look-alikes ("5시 시리즈", "3시세끼 재방송").

rules.py finds the candidates, the encoder rejects the fakes, rules.py computes the time and removes it.
Usage: python3 train.py [--base klue/roberta-base] [--seeds 0 1 2] [--save DIR]    Needs torch and transformers.
"""
import argparse
import collections
import json
import random
import re
import sys
from pathlib import Path

import torch
from transformers import AutoModelForSequenceClassification, AutoTokenizer

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import benchmark
import rules

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
EPOCHS, BATCH = 6, 32
QUOTES = str.maketrans("", "", "\"'‘’“”「」『』《》〈〉<>")  # quoted titles would give the fakes away


def bigrams(text):
    text = re.sub(r"[\s\W]", "", re.sub(r"\d+", "0", text))
    return {text[i:i + 2] for i in range(len(text) - 1)}


def neighbourhood(text, fake):
    """Entries that share a fake expression stay on the same side of the validation split."""
    if not fake:
        return text
    at = text.index(fake[0])
    return re.sub(r"\s", "", text[max(0, at - 3):at + len(fake[0]) + 4])


def load_training(cases):
    """(text, begin, end, is it a real time, group) without any phrase that resembles a scored case."""
    scored, rows, dropped = [bigrams(case["text"]) for case in cases], [], 0
    for line in (HERE / "training.jsonl").read_text(encoding="utf-8").splitlines():
        text, fake = (entry := json.loads(line))["text"], entry["fake"]
        grams = bigrams(text)
        if any(len(grams & other) >= .5 * len(grams | other) for other in scored):
            dropped += 1
            continue
        spans = [m.span() for word in fake for m in re.finditer(r"(?<![\d열])" + re.escape(word), text)]
        for begin, end in rules.candidates(text):
            real = not any(a < end and b > begin for a, b in spans)
            rows.append((text, begin, end, int(real), neighbourhood(text, fake)))
    print(f"{len(rows)} candidates, {sum(row[3] for row in rows)} real; {dropped} phrases dropped because they resemble a case")
    return rows


def encode(tokenizer, model, rows):
    inputs = tokenizer([text[a:b] for text, a, b, *_ in rows],
                       [f"{text[:a].translate(QUOTES)} < {text[a:b]} > {text[b:].translate(QUOTES)}" for text, a, b, *_ in rows],
                       padding=True, truncation=True, max_length=64, return_tensors="pt").to(DEVICE)
    if getattr(model.config, "type_vocab_size", 1) == 1:
        inputs.pop("token_type_ids", None)
    return inputs


def predict(tokenizer, model, rows):
    model.eval()
    with torch.no_grad():
        return [p for i in range(0, len(rows), 64)
                for p in model(**encode(tokenizer, model, rows[i:i + 64])).logits.float().softmax(1)[:, 1].tolist()]


def train(base, seed, rows):
    """The model and the cut: the highest one up to 0.5 that keeps 99% of the real times of the validation part."""
    torch.manual_seed(seed)
    groups = sorted({row[4] for row in rows})
    random.Random(0).shuffle(groups)
    held_out = set(groups[:len(groups) // 6])
    training, validation = [r for r in rows if r[4] not in held_out], [r for r in rows if r[4] in held_out]
    tokenizer = AutoTokenizer.from_pretrained(base)
    model = AutoModelForSequenceClassification.from_pretrained(base, num_labels=2, dtype=torch.float32).to(DEVICE)
    rate = 5e-5 if "small" in base else 3e-5
    parts = [[p for name, p in model.named_parameters() if ("classifier" in name) == head] for head in (False, True)]
    optimizer = torch.optim.AdamW([{"params": parts[0], "lr": rate}, {"params": parts[1], "lr": 5 * rate}], weight_decay=.01)
    steps = EPOCHS * (len(training) // BATCH + 1)
    schedule = torch.optim.lr_scheduler.LambdaLR(optimizer, lambda s: min(1, s / (.1 * steps)) * max(0, 1 - s / steps))
    shuffler = random.Random(seed)
    for _ in range(EPOCHS):
        model.train()
        shuffler.shuffle(training)
        for i in range(0, len(training), BATCH):
            batch = training[i:i + BATCH]
            logits = model(**encode(tokenizer, model, batch)).logits.float()
            torch.nn.functional.cross_entropy(logits, torch.tensor([row[3] for row in batch], device=DEVICE),
                                              label_smoothing=.05).backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            optimizer.step()
            schedule.step()
            optimizer.zero_grad()
    scores = predict(tokenizer, model, validation)
    real = sorted(p for p, row in zip(scores, validation) if row[3])
    cut = min(.5, real[len(real) // 100])
    kept = sum(p >= cut for p in real)
    fakes = [p for p, row in zip(scores, validation) if not row[3]]
    print(f"{base} seed {seed}: validation keeps {kept}/{len(real)} real times, rejects {sum(p < cut for p in fakes)}/{len(fakes)} fakes")
    return tokenizer, model, cut


def evaluate(tokenizer, model, cut, cases):
    """End-to-end results, judged like every other strategy."""
    rows = [(case["text"], *span) for case in cases for span in rules.candidates(case["text"])]
    kept = collections.defaultdict(list)
    for (text, *span), probability in zip(rows, predict(tokenizer, model, rows)):
        if probability >= cut:
            kept[text].append(span)
    stored = {case["text"]: rules.parse_span(case["text"], *spans[0]) if len(spans := kept[case["text"]]) == 1 else None
              for case in cases}
    for split, counts in benchmark.summarize(cases, stored).items():
        print(f"  {split:9} {counts['correct']}/{counts['total']}, harmful {counts['wrong_time'] + counts['wrong_text']}, "
              f"kept {counts['kept']} | {counts['categories']}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--base", default="klue/roberta-base")
    parser.add_argument("--seeds", type=int, nargs="+", default=[0, 1, 2])
    parser.add_argument("--save", type=Path, help="write each trained model here; keep the weights out of git")
    args = parser.parse_args()
    cases = benchmark.load_cases()
    rows = load_training(cases)
    for seed in args.seeds:
        tokenizer, model, cut = train(args.base, seed, rows)
        evaluate(tokenizer, model, cut, cases)
        if args.save:
            model.save_pretrained(args.save / str(seed))
            tokenizer.save_pretrained(args.save / str(seed))


if __name__ == "__main__":
    main()
