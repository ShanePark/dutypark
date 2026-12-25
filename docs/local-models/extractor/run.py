#!/usr/bin/env python3
"""Compares training, prompts and workflows for a small text model that finds the time and writes the text without it.

    python3 run.py ask --levels short shots --workflows single steps4         the model as it is
    python3 run.py train --workflows single --seeds 0                         trains, saves an adapter
    python3 run.py ask --levels label --workflows single --adapter NAME       the trained model
    python3 run.py average --workflows single --seeds 0 1 2                   one adapter, the mean of several seeds
    python3 run.py export --adapter NAME --llama-cpp DIR                      the trained model as one file for a server
    python3 run.py ask --workflows chain --url http://localhost:8080 --base NAME   that file on a llama.cpp server
    python3 run.py compare                                                    the table of all runs

Choose with --on validation, check, hard or their -variants. The other sets are only for the finished model, see README.md.
Needs torch, transformers, peft and bitsandbytes, except with --url. Runs on an NVIDIA GPU or on a CPU, best one with AMX.
"""
import argparse
import collections
import copy
import json
import math
import os
import random
import runpy
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

os.environ.setdefault("USE_HUB_KERNELS", "NO")  # otherwise transformers downloads and compiles code from the Hub

import workflows
from workflows import benchmark

WORK = benchmark.RAW / "extractor"
BASE = "kakaocorp/kanana-1.5-2.1b-instruct-2505"
LAYERS = ["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]
LONGEST = {"exists": 6, "clock": 14, "half": 10, "time": 14, "text": 60, "single": 70, "chain": 80, "production": 160}


# --- model ----------------------------------------------------------------------------------------

def allow_kanana():
    """transformers 5.27.1 refuses Kanana's 24 attention heads, although the model sets head_dim."""
    from transformers import LlamaConfig
    LlamaConfig.__class_validators__ = [v for v in LlamaConfig.__class_validators__ if v.__name__ != "validate_architecture"]


def load(base, adapter=None):
    """The base model with its weights rounded to 4 bits (NF4), like on the small server."""
    global torch, bitsandbytes
    import bitsandbytes
    import torch
    from transformers import AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
    allow_kanana()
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
    """Greedy answers and how likely the model finds each of them. What all questions start with is computed once, and only
    questions of equal length share a batch, so that no padding can change an answer."""
    with torch.inference_mode():
        rows = [encode(tokenizer, q) for q in questions]
        shared = common(rows)
        prefix = model(torch.tensor([rows[0][:shared]], device=model.device), use_cache=True, logits_to_keep=1).past_key_values
        by_length, answers, sure = collections.defaultdict(list), [None] * len(rows), [0.0] * len(rows)
        for n, row in enumerate(rows):
            by_length[len(row)].append(n)
        for length, group in by_length.items():
            batch = min(16, max(1, 8000 // length))  # every entry of a batch needs its own copy of the cache
            for at in range(0, len(group), batch):
                part = group[at:at + batch]
                cache = copy.deepcopy(prefix)
                cache.batch_repeat_interleave(len(part))
                tokens = torch.tensor([rows[n] for n in part], device=model.device)
                steps = []  # log-probability of the chosen token, per step

                def note(_, scores):
                    steps.append(scores.float().log_softmax(-1).max(-1).values)
                    return scores

                output = model.generate(input_ids=tokens, attention_mask=torch.ones_like(tokens), past_key_values=cache, do_sample=False,
                                        max_new_tokens=longest, pad_token_id=tokenizer.eos_token_id, tokenizer=tokenizer,
                                        stop_strings=["\n\n"], logits_processor=[note])[:, tokens.shape[1]:]
                after_end = (output == tokenizer.eos_token_id).cumsum(1) - (output == tokenizer.eos_token_id).int() > 0
                chances = torch.stack(steps, 1).masked_fill(after_end, 0).sum(1).exp().tolist()
                for n, reply, chance in zip(part, tokenizer.batch_decode(output, skip_special_tokens=True), chances):
                    answers[n], sure[n] = reply, chance
    return answers, sure


def served(url, questions, longest):
    """replies() of a llama.cpp server, one request at a time like the backend sends them."""
    answers, sure = [], []
    for question in questions:
        body = {"messages": question, "temperature": 0, "max_tokens": longest, "stop": ["\n\n"], "logprobs": True, "cache_prompt": True}
        request = urllib.request.Request(f"{url.rstrip('/')}/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=300) as response:
            choice = json.load(response)["choices"][0]
        answers.append(choice["message"]["content"].removesuffix("<|eot_id|>"))  # the server writes Kanana's end token out
        sure.append(math.exp(sum(token["logprob"] for token in choice["logprobs"]["content"])))
    return answers, sure


# --- training -------------------------------------------------------------------------------------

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
    losses, started, partial = [], time.time(), WORK / "adapters" / f"{name}.partial"  # a run takes over an hour, so it can be continued
    done = torch.load(partial) if partial.exists() else {"losses": []}
    if done["losses"]:
        for weight, saved in zip(weights, done["weights"], strict=True):
            weight.data.copy_(saved)
        optimizer.load_state_dict(done["optimizer"])
        schedule.load_state_dict(done["schedule"])
        print(f"  continues after step {len(done['losses'])}", flush=True)
    for epoch in range(args.epochs):
        for part in batches(rows, args.batch, rng):
            if len(losses) < len(done["losses"]):
                losses.append(done["losses"][len(losses)])
                continue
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
                print(f"  step {len(losses)}: loss {sum(losses[-50:]) / 50:.4f}, {(time.time() - started) / (len(losses) - len(done['losses'])):.2f} s per step", flush=True)
            if len(losses) == args.stop:
                return
            if len(losses) % 100 == 0:
                partial.parent.mkdir(parents=True, exist_ok=True)
                torch.save({"weights": [w.data for w in weights], "optimizer": optimizer.state_dict(), "schedule": schedule.state_dict(), "losses": losses},
                           partial.with_suffix(".new"))
                partial.with_suffix(".new").replace(partial)
    model.save_pretrained(WORK / "adapters" / name)
    partial.unlink(missing_ok=True)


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

def cases_for(on):
    if on == "scored":
        return workflows.scored_cases()
    if on.endswith("-variants"):
        return [variant for case in cases_for(on.removesuffix("-variants")) for variant in workflows.variants(case)]
    if on in workflows.TESTS:
        return [{"split": on, "category": case.get("source", ""), "contents": None, **case} for case in workflows.load(on)]
    # "prompts" are training phrases, so that improving a prompt does not wear out the validation phrases.
    return [workflows.as_case(e, on) for e in (workflows.training()[:150] if on == "prompts" else workflows.load("validation"))]


def ask(args):
    pool, cases = workflows.training(), cases_for(args.on)
    model, tokenizer = (None, None) if args.url else load(args.base, args.adapter and WORK / "adapters" / args.adapter)
    for level in args.levels:
        for workflow in args.workflows:
            if level == "production" and workflow != "single":
                continue
            name = "+".join(filter(None, [Path(args.base).name if not args.adapter else args.adapter, level, workflow]))
            path = WORK / "runs" / args.on / f"{name}.json"
            if path.exists() and not args.again:
                continue
            started, sure = time.time(), {}

            def answer(task, questions):
                longest = LONGEST["production" if level == "production" else task]
                texts, chances = served(args.url, questions, longest) if args.url else replies(model, tokenizer, questions, longest)
                for question, chance in zip(questions, chances):  # an answer is as sure as all its requests together
                    text = question[-1]["content"].split("\n시각: ")[0].removeprefix("일정: ")
                    sure[text] = sure.get(text, 1) * chance
                return texts

            stored, trace = workflows.run(workflow, level, [c["text"] for c in cases], answer, pool)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps({"stored": stored, "sure": sure, "trace": trace, "seconds": time.time() - started},
                                       ensure_ascii=False, indent=0), encoding="utf-8")
            show(name, summary(cases, stored), time.time() - started)


def summary(cases, stored):
    """Cases of human.jsonl have no agreed remaining text. There only the time counts."""
    cases = [{**c, "contents": c.get("contents") or [benchmark.tidy((stored[c["text"]][0] or {}).get("content", ""))]} for c in cases]
    return benchmark.summarize(cases, {t: s for t, (s, _) in stored.items()}, {t for t, (_, bad) in stored.items() if bad})


def show(name, result, seconds):
    for part, c in result.items():
        print(f"{name:75} {part:10} {100 * c['correct'] / c['total']:5.1f}% correct, harmful {100 * (c['wrong_time'] + c['wrong_text']) / c['total']:4.1f}% "
              f"(time {c['wrong_time']}, text {c['wrong_text']}), missed {c['kept']}, unusable {c['invalid']}, {seconds:.0f} s", flush=True)


def compare(args):
    cases = cases_for(args.on)
    for path in sorted((WORK / "runs" / args.on).glob("*.json")):
        run = json.loads(path.read_text(encoding="utf-8"))
        stored = {text: answer if run.get("sure", {}).get(text, 1) >= args.cut else [None, False] for text, answer in run["stored"].items()}
        show(path.stem, summary(cases, stored), run["seconds"])


def average(args):
    """One adapter that changes the model by the mean of what the seeds change it by. The factors are put side by side, so that
    their product is the sum of the seeds' products."""
    import torch
    from safetensors.torch import load_file, save_file
    name = f"{Path(args.base).name}-{args.levels[0]}-{args.workflows[0]}"
    folders, target = [WORK / "adapters" / f"{name}-s{seed}{args.tag}" for seed in args.seeds], WORK / "adapters" / f"{name}-avg{args.tag}"
    parts = [load_file(folder / "adapter_model.safetensors") for folder in folders]
    joined = {key: torch.cat([part[key] for part in parts]) if "lora_A" in key else torch.cat([part[key] / len(parts) for part in parts], 1)
              for key in parts[0]}
    config = json.loads((folders[0] / "adapter_config.json").read_text(encoding="utf-8"))
    config["r"] *= len(parts)
    config["lora_alpha"] *= len(parts)  # the scale stays alpha / r
    target.mkdir()
    save_file(joined, target / "adapter_model.safetensors", {"format": "pt"})
    (target / "adapter_config.json").write_text(json.dumps(config, indent=2), encoding="utf-8")
    print(target)


def export(args):
    """One GGUF file for a llama.cpp or Ollama server: the adapter is added to the unrounded base model, then all is rounded."""
    import torch
    from peft import PeftModel
    from transformers import AutoModelForCausalLM, AutoTokenizer
    allow_kanana()
    merged, target = WORK / "merged" / args.adapter, WORK / "gguf" / f"{args.adapter}-{args.quantization}.gguf"
    target.parent.mkdir(parents=True, exist_ok=True)
    model = AutoModelForCausalLM.from_pretrained(args.base, dtype=torch.float32)
    PeftModel.from_pretrained(model, WORK / "adapters" / args.adapter).merge_and_unload().to(torch.float16).save_pretrained(merged)
    AutoTokenizer.from_pretrained(args.base).save_pretrained(merged)
    del model
    full = merged / "f16.gguf"
    sys.path[:0] = [str(args.llama_cpp), str(args.llama_cpp / "gguf-py")]
    sys.argv = ["convert_hf_to_gguf.py", str(merged), "--outtype", "f16", "--outfile", str(full)]
    runpy.run_path(str(args.llama_cpp / sys.argv[0]), run_name="__main__")
    subprocess.run([args.quantize, full, target, args.quantization], check=True)
    shutil.rmtree(merged)
    print(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("ask", "train", "average", "export", "compare"))
    parser.add_argument("--base", default=BASE)
    parser.add_argument("--levels", nargs="+", choices=workflows.LEVELS, default=["label"])
    parser.add_argument("--workflows", nargs="+", choices=list(workflows.WORKFLOWS), default=list(workflows.WORKFLOWS))
    parser.add_argument("--on", default="validation", choices=(
        "prompts", "validation", "scored", *workflows.TESTS, *(f"{name}-variants" for name in ("validation", *workflows.TESTS[:3]))))
    parser.add_argument("--adapter")
    parser.add_argument("--url", help="ask a llama.cpp server; --base then only names the run")
    parser.add_argument("--llama-cpp", type=Path, help="export: the source of llama.cpp, for its converter")
    parser.add_argument("--quantize", default="llama-quantize", help="export: the program that rounds the weights")
    parser.add_argument("--quantization", default="Q4_K_M")
    parser.add_argument("--cut", type=float, default=0, help="compare: keep entries unchanged when the model is less sure than this")
    parser.add_argument("--again", action="store_true", help="repeat runs that are already there")
    parser.add_argument("--seeds", type=int, nargs="+", default=[0])
    parser.add_argument("--phrases", type=int, help="train on the first ones only, to see what more of them bring")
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
                train(args.base, workflows.training(args.phrases), workflow, args.levels[0], seed, args)
    else:
        {"ask": ask, "average": average, "export": export, "compare": compare}[args.command](args)


if __name__ == "__main__":
    main()
