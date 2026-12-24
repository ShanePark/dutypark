#!/usr/bin/env python3
"""Compares training, prompts and workflows for a small text model that finds the time and writes the text without it.

    python3 run.py ask --levels short shots --workflows single steps4         the model as it is
    python3 run.py train --workflows single --seeds 0                         trains, saves an adapter
    python3 run.py ask --levels label --workflows single --adapter NAME       the trained model
    python3 run.py compare                                                    the table of all runs

ask answers the phrases kept for choosing (--on validation). --on scored answers the benchmark, once the choice is made.
Needs torch, transformers, peft and bitsandbytes. Runs on an NVIDIA GPU or on a CPU, best one with AMX.
"""
import argparse
import collections
import copy
import json
import math
import os
import random
import time
from pathlib import Path

os.environ.setdefault("USE_HUB_KERNELS", "NO")  # otherwise transformers downloads and compiles code from the Hub

import workflows
from workflows import benchmark

WORK = benchmark.RAW / "extractor"
BASE = "kakaocorp/kanana-1.5-2.1b-instruct-2505"
LAYERS = ["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]
LONGEST = {"exists": 6, "clock": 14, "half": 10, "time": 14, "text": 60, "single": 70, "chain": 80, "production": 160}


# --- model ----------------------------------------------------------------------------------------

def load(base, adapter=None):
    """The base model with its weights rounded to 4 bits (NF4), like on the small server."""
    global torch, bitsandbytes
    import bitsandbytes
    import torch
    from transformers import AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig, LlamaConfig
    # transformers 5.27.1 refuses Kanana's 24 attention heads, although the model sets head_dim.
    LlamaConfig.__class_validators__ = [v for v in LlamaConfig.__class_validators__ if v.__name__ != "validate_architecture"]
    cuda = torch.cuda.is_available()
    model = AutoModelForCausalLM.from_pretrained(
        base, dtype=torch.float32, device_map={"": 0 if cuda else "cpu"}, quantization_config=BitsAndBytesConfig(
            load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_use_double_quant=True, bnb_4bit_compute_dtype=torch.float32))
    if not cuda:
        expand(model)
    model.requires_grad_(False)
    if adapter:
        from peft import PeftModel
        model = PeftModel.from_pretrained(model, adapter)
        if not cuda:
            model = model.merge_and_unload()
    return model.eval(), AutoTokenizer.from_pretrained(base)


def expand(model):
    """Computing with packed 4-bit weights is slow on a CPU, so the same rounded weights are stored in bfloat16."""
    for name, layer in list(model.named_modules()):
        if isinstance(layer, bitsandbytes.nn.Linear4bit):
            weight = bitsandbytes.functional.dequantize_4bit(layer.weight.data, layer.weight.quant_state).to(torch.bfloat16)
            plain = torch.nn.Linear(weight.shape[1], weight.shape[0], bias=False, device="meta")
            plain.weight = torch.nn.Parameter(weight, requires_grad=False)
            parent, _, child = name.rpartition(".")
            setattr(model.get_submodule(parent), child, plain)
    model.is_loaded_in_4bit = model.is_quantized = False
    for holder, name in ((model, "hf_quantizer"), (model, "quantization_method"), (model.config, "quantization_config")):
        if hasattr(holder, name):
            delattr(holder, name)
    model.to(torch.bfloat16)


def encode(tokenizer, messages):
    chat = tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False)
    return tokenizer.encode(chat, add_special_tokens=False)


def common(rows):
    """How many first tokens all rows share, leaving at least one token of each."""
    count = 0
    while all(len(row) > count + 1 and row[count] == rows[0][count] for row in rows):
        count += 1
    return count


def replies(model, tokenizer, questions, longest):
    """Greedy answers. What all questions start with is computed once, and only questions of equal length share a batch,
    so that no padding can change an answer."""
    with torch.inference_mode():
        rows = [encode(tokenizer, q) for q in questions]
        shared = common(rows)
        prefix = model(torch.tensor([rows[0][:shared]], device=model.device), use_cache=True, logits_to_keep=1).past_key_values
        by_length, answers = collections.defaultdict(list), [None] * len(rows)
        for n, row in enumerate(rows):
            by_length[len(row)].append(n)
        for length, group in by_length.items():
            batch = min(16, max(1, 8000 // length))  # every entry of a batch needs its own copy of the cache
            for at in range(0, len(group), batch):
                part = group[at:at + batch]
                cache = copy.deepcopy(prefix)
                cache.batch_repeat_interleave(len(part))
                tokens = torch.tensor([rows[n] for n in part], device=model.device)
                output = model.generate(input_ids=tokens, attention_mask=torch.ones_like(tokens), past_key_values=cache, do_sample=False,
                                        max_new_tokens=longest, pad_token_id=tokenizer.eos_token_id, tokenizer=tokenizer,
                                        stop_strings=["\n\n"])
                for n, reply in zip(part, tokenizer.batch_decode(output[:, tokens.shape[1]:], skip_special_tokens=True)):
                    answers[n] = reply
    return answers


# --- training -------------------------------------------------------------------------------------

def split():
    """(training, validation) phrases, without any that resemble a scored case."""
    scored = [workflows.bigrams(case["text"]) for case in workflows.scored_cases()]
    kept = [e for e in workflows.load_phrases() if not workflows.resembles(e["text"], scored)]
    random.Random(0).shuffle(kept)
    size = len(kept) // 10
    return kept[size:], kept[:size]


def train(base, entries, workflow, level, seed, args):
    from peft import LoraConfig, get_peft_model
    model, tokenizer = load(base)
    torch.manual_seed(seed)
    first = model.config.num_hidden_layers - args.layers
    model = get_peft_model(model, LoraConfig(r=args.rank, lora_alpha=2 * args.rank, lora_dropout=args.dropout, target_modules=LAYERS,
                                             layers_to_transform=list(range(first, first + args.layers)), task_type="CAUSAL_LM"))
    rows = [(encode(tokenizer, workflows.prompt(level, task, e["text"], workflows.context(task, e) if e["start"] else None)),
             tokenizer.encode(workflows.expected(task, e), add_special_tokens=False) + [tokenizer.eos_token_id])
            for task in workflows.WORKFLOWS[workflow] for e in entries if workflows.expected(task, e) is not None]
    weights, rng = [p for p in model.parameters() if p.requires_grad], random.Random(seed)
    optimizer = torch.optim.AdamW(weights, lr=args.rate, weight_decay=0.01)
    steps = args.epochs * (len(rows) // args.batch)
    schedule = torch.optim.lr_scheduler.LambdaLR(optimizer, lambda step: min(
        (step + 1) / (.05 * steps), .05 + .95 * (1 + math.cos(math.pi * step / steps)) / 2))
    name = f"{Path(base).name}-{level}-{workflow}-s{seed}{args.tag}"
    print(f"{name}: {len(rows)} rows, {steps} steps, {sum(len(q) + len(a) for q, a in rows) / len(rows):.0f} tokens", flush=True)
    model.train()
    losses, started = [], time.time()
    for epoch in range(args.epochs):
        for part in batches(rows, args.batch, rng):
            loss = answer_loss(model, part)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(weights, 1.0)
            optimizer.step()
            schedule.step()
            optimizer.zero_grad()
            losses.append(loss.item())
            if not math.isfinite(losses[-1]):
                raise SystemExit(f"the loss is {losses[-1]} at step {len(losses)}")
            if len(losses) % 20 == 0:
                print(f"  step {len(losses)}: loss {sum(losses[-50:]) / 50:.4f}, {(time.time() - started) / len(losses):.2f} s per step", flush=True)
            if len(losses) == args.stop:
                return
    model.save_pretrained(WORK / "adapters" / name)


def batches(rows, size, rng):
    """Every row once per epoch, in batches of similar length to save padding."""
    rows = rng.sample(rows, len(rows))
    parts = []
    for at in range(0, len(rows), 16 * size):
        window = sorted(rows[at:at + 16 * size], key=lambda row: len(row[0]) + len(row[1]))
        parts += [window[i:i + size] for i in range(0, len(window), size) if len(window[i:i + size]) == size]
    return rng.sample(parts, len(parts))


def answer_loss(model, part):
    """Cross-entropy of the answers only. The instructions that all questions start with are computed once per batch.
    Padding follows the answer, so no mask is needed."""
    inner, shared = model.get_base_model(), common([q for q, _ in part])
    tokens = torch.zeros(len(part), max(len(q) + len(a) for q, a in part) - shared, dtype=torch.long)
    for n, (q, a) in enumerate(part):
        tokens[n, :len(q) + len(a) - shared] = torch.tensor((q + a)[shared:])
    cache = inner.model(torch.tensor([part[0][0][:shared]], device=inner.device), use_cache=True).past_key_values
    cache.batch_repeat_interleave(len(part))
    hidden = inner.model(tokens.to(inner.device), past_key_values=cache, use_cache=True).last_hidden_state
    at = [(n, len(q) - shared - 1 + i) for n, (q, a) in enumerate(part) for i in range(len(a))]
    logits = inner.lm_head(hidden[[n for n, _ in at], [i for _, i in at]]).float()
    return torch.nn.functional.cross_entropy(logits, torch.tensor([t for _, a in part for t in a], device=logits.device))


# --- commands -------------------------------------------------------------------------------------

def cases_for(on, pool, valid):
    if on == "scored":
        return workflows.scored_cases()
    # "prompts" are training phrases, so that improving a prompt does not wear out the validation phrases.
    return [workflows.as_case(e, on) for e in (pool[:150] if on == "prompts" else valid)]


def ask(args):
    pool, valid = split()
    cases = cases_for(args.on, pool, valid)
    model, tokenizer = load(args.base, args.adapter and WORK / "adapters" / args.adapter)
    for level in args.levels:
        for workflow in args.workflows:
            if level == "production" and workflow != "single":
                continue
            name = "+".join(filter(None, [Path(args.base).name if not args.adapter else args.adapter, level, workflow]))
            path = WORK / "runs" / args.on / f"{name}.json"
            if path.exists() and not args.again:
                continue
            started = time.time()
            stored, trace = workflows.run(
                workflow, level, [c["text"] for c in cases],
                lambda task, questions: replies(model, tokenizer, questions, LONGEST["production" if level == "production" else task]), pool)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps({"stored": stored, "trace": trace, "seconds": time.time() - started}, ensure_ascii=False, indent=0), encoding="utf-8")
            show(name, summary(cases, stored), time.time() - started)


def summary(cases, stored):
    return benchmark.summarize(cases, {t: s for t, (s, _) in stored.items()}, {t for t, (_, bad) in stored.items() if bad})


def show(name, result, seconds):
    for part, c in result.items():
        print(f"{name:75} {part:10} {100 * c['correct'] / c['total']:5.1f}% correct, harmful {100 * (c['wrong_time'] + c['wrong_text']) / c['total']:4.1f}% "
              f"(time {c['wrong_time']}, text {c['wrong_text']}), missed {c['kept']}, unusable {c['invalid']}, {seconds:.0f} s", flush=True)


def compare(args):
    cases = cases_for(args.on, *split())
    for path in sorted((WORK / "runs" / args.on).glob("*.json")):
        run = json.loads(path.read_text(encoding="utf-8"))
        show(path.stem, summary(cases, run["stored"]), run["seconds"])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("ask", "train", "compare"))
    parser.add_argument("--base", default=BASE)
    parser.add_argument("--levels", nargs="+", choices=workflows.LEVELS, default=["label"])
    parser.add_argument("--workflows", nargs="+", choices=list(workflows.WORKFLOWS), default=list(workflows.WORKFLOWS))
    parser.add_argument("--on", choices=("prompts", "validation", "scored"), default="validation")
    parser.add_argument("--adapter")
    parser.add_argument("--again", action="store_true", help="repeat runs that are already there")
    parser.add_argument("--seeds", type=int, nargs="+", default=[0])
    parser.add_argument("--epochs", type=int, default=3)
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--rate", type=float, default=2e-4)
    parser.add_argument("--rank", type=int, default=16)
    parser.add_argument("--dropout", type=float, default=0.0, help="slow on a CPU")
    parser.add_argument("--layers", type=int, default=32, help="train only the last ones")
    parser.add_argument("--tag", default="", help="added to the adapter's name")
    parser.add_argument("--stop", type=int, help="stop after this many steps without saving, to measure the speed")
    args = parser.parse_args()
    if args.command == "train":
        for seed in args.seeds:
            for workflow in args.workflows:
                train(args.base, split()[0], workflow, args.levels[0], seed, args)
    else:
        {"ask": ask, "compare": compare}[args.command](args)


if __name__ == "__main__":
    main()
