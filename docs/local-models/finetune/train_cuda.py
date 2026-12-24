"""The part of train.py that runs the model, for an NVIDIA GPU: the base model in 4 bits, so that 4 GB are enough.

Needs torch, transformers, peft and bitsandbytes.
"""
import gc
import json
import math
import os
import random

os.environ.setdefault("USE_HUB_KERNELS", "NO")  # otherwise transformers downloads and compiles code from the Hub
import torch
from peft import LoraConfig, PeftModel, get_peft_model
from transformers import AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig, LlamaConfig

LAYERS = ["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]
# transformers 5.27.1 refuses Kanana's 24 attention heads, although the model sets head_dim.
LlamaConfig.__class_validators__ = [v for v in LlamaConfig.__class_validators__ if v.__name__ != "validate_architecture"]


def load(base, adapter=None):
    """Computes in float32: on a GTX 1650 Ti, which has no bfloat16, float16 was four times slower."""
    gc.collect()  # an earlier model with an adapter stays on the GPU until then
    torch.cuda.empty_cache()
    model = AutoModelForCausalLM.from_pretrained(base, dtype=torch.float32, device_map={"": 0}, quantization_config=BitsAndBytesConfig(
        load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_use_double_quant=True, bnb_4bit_compute_dtype=torch.float32))
    if adapter:
        model = PeftModel.from_pretrained(model, adapter)
    return model.eval(), AutoTokenizer.from_pretrained(base)


def prefix(tokenizer, question):
    text = tokenizer.apply_chat_template([{"role": "user", "content": question}], add_generation_prompt=True, tokenize=False)
    return tokenizer.encode(text, add_special_tokens=False)


def answer_logits(model, rows, share=True):
    """Logits that predict each row's answer, one line per answer token; rows are (tokens before the answer, answer).

    All questions start with the same instruction, so it is read once per batch. That changes the speed, not the result."""
    llama = model.get_base_model() if isinstance(model, PeftModel) else model
    befores = [before for before, _ in rows]
    shared = min(len(os.path.commonprefix(befores)), min(map(len, befores)) - 1) if share else 0
    cache = None
    if shared:
        cache = llama.model(torch.tensor([befores[0][:shared]]).cuda(), use_cache=True).cache
        cache.batch_repeat_interleave(len(rows))
    rows = [(before[shared:], answer) for before, answer in rows]
    tokens = torch.zeros(len(rows), max(len(before) + len(answer) for before, answer in rows), dtype=torch.long)
    for n, (before, answer) in enumerate(rows):
        tokens[n, :len(before) + len(answer)] = torch.tensor(before + answer)  # padding follows the answer, so no mask
    hidden = llama.model(tokens.cuda(), cache=cache, use_cache=cache is not None).last_hidden_state
    at = [(n, len(before) - 1 + i) for n, (before, answer) in enumerate(rows) for i in range(len(answer))]
    return llama.lm_head(hidden[[n for n, _ in at], [i for _, i in at]]).float()


@torch.no_grad()
def judge(model, tokenizer, questions, answers, batch=16):
    """{answer: log-probability} for each question."""
    endings = [tokenizer.encode(answer, add_special_tokens=False) for answer in answers]
    prefixes = [prefix(tokenizer, question) for question in questions]
    order, results = sorted(range(len(questions)), key=lambda i: len(prefixes[i])), [None] * len(questions)
    for at in range(0, len(order), batch):
        part = order[at:at + batch]
        rows = [(prefixes[i], ending) for i in part for ending in endings]
        logp = answer_logits(model, rows).log_softmax(-1)
        picked = logp.gather(1, torch.tensor([t for _, ending in rows for t in ending], device=logp.device)[:, None])[:, 0]
        sums = [chunk.sum().item() for chunk in picked.split([len(ending) for _, ending in rows])]
        for n, i in enumerate(part):
            results[i] = dict(zip(answers, sums[n * len(answers):]))
    return results


def rate_at(step, iters, rate):
    """Warmup and cosine decay like mlx_fit. The last factor undoes the bias correction, which the Adam of MLX does not have:
    without it the same rate trains with steps two to six times smaller."""
    warmup = iters // 10
    if step < warmup:
        planned = 1e-7 + (rate - 1e-7) * step / warmup
    else:
        planned = rate / 20 + (rate - rate / 20) * (1 + math.cos(math.pi * (step - warmup) / (iters - warmup))) / 2
    return planned * (1 - .9 ** (step + 1)) / math.sqrt(1 - .999 ** (step + 1))


def fit(base, data, adapter, seed, args, rank=8, blocks=16):
    """Train a LoRA adapter on the answers only and save it. The same settings as mlx_fit in train.py."""
    torch.manual_seed(seed)
    model, tokenizer = load(base)
    model.requires_grad_(False)
    last = model.config.num_hidden_layers
    model = get_peft_model(model, LoraConfig(r=rank, lora_alpha=args.scale * rank, lora_dropout=0.0, target_modules=LAYERS,
                                             layers_to_transform=list(range(last - blocks, last)), task_type="CAUSAL_LM"))
    rows = []
    for line in (data / "train.jsonl").read_text(encoding="utf-8").splitlines():
        user, assistant = json.loads(line)["messages"]
        rows.append((prefix(tokenizer, user["content"]),
                     tokenizer.encode(assistant["content"], add_special_tokens=False) + [tokenizer.eos_token_id]))
    rows.sort(key=lambda row: len(row[0]) + len(row[1]))
    batches = [rows[i:i + args.batch] for i in range(0, len(rows) - args.batch + 1, args.batch)]
    iters, rng, queue = args.iters, random.Random(seed), []
    weights = [p for p in model.parameters() if p.requires_grad]
    optimizer = torch.optim.Adam(weights)

    model.train()
    losses = []
    for step in range(iters):
        if not queue:
            queue = batches[:]
            rng.shuffle(queue)
        part = queue.pop()
        for group in optimizer.param_groups:
            group["lr"] = rate_at(step, iters, args.rate)
        loss = torch.nn.functional.cross_entropy(answer_logits(model, part), torch.tensor([t for _, a in part for t in a]).cuda())
        loss.backward()
        optimizer.step()
        optimizer.zero_grad()
        losses.append(loss.item())
        if not math.isfinite(losses[-1]):
            raise SystemExit(f"the loss is {losses[-1]} at step {step}")
        if (step + 1) % 50 == 0:
            print(f"  step {step + 1}: loss {sum(losses[-50:]) / 50:.3f}", flush=True)
    model.save_pretrained(adapter)
    return model.eval(), tokenizer
