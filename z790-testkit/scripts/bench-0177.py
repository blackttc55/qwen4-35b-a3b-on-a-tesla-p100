import json, sys, urllib.request, time, os

PORT = int(os.environ.get("PORT", "8082"))
URL = f"http://127.0.0.1:{PORT}/v1/chat/completions"

chat = "Explain in plain language why a database index makes reads faster, with one concrete example."
code = "Write a Python function that parses a CSV of NBA box scores and returns the top 5 scorers. Include error handling."

def post(payload, timeout=1800):
    b = json.dumps(payload).encode()
    r = urllib.request.urlopen(urllib.request.Request(URL, data=b,
        headers={"Content-Type": "application/json"}), timeout=timeout)
    return json.load(r)

def gen(p, n=256):
    j = post({"model": "qwen4", "messages": [{"role": "user", "content": p}],
              "max_tokens": n, "temperature": 0,
              "chat_template_kwargs": {"enable_thinking": False}})
    t = j.get("timings", {})
    return (t.get("predicted_per_second", 0), t.get("draft_n", 0),
            t.get("draft_n_accepted", 0), t.get("prompt_per_second", 0))

def prefill(tokens=20000):
    filler = ("The quick brown fox jumps over the lazy dog. " * 40 + "\n")
    body = "Summarise the following text in one sentence.\n\n"
    while len(body) < tokens * 4:
        body += filler
    j = post({"model": "qwen4", "messages": [{"role": "user", "content": body}],
              "max_tokens": 8, "temperature": 0,
              "chat_template_kwargs": {"enable_thinking": False}})
    t = j.get("timings", {})
    return t.get("prompt_per_second", 0), t.get("prompt_n", 0)

label = sys.argv[1] if len(sys.argv) > 1 else "run"
res = {}
for name, p in (("chat", chat), ("code", code)):
    rs, dn, da = [], 0, 0
    for _ in range(5):
        d, n, a, _pf = gen(p)
        rs.append(d); dn += n; da += a
    warm = rs[1:]
    m = sum(warm) / len(warm)
    res[name] = m
    print(f"{label} | {name}: " + " ".join(f"{r:.1f}" for r in rs) +
          f" | warm avg {m:.1f} | acc {100*da/max(dn,1):.1f}%", flush=True)
pf, pn = prefill()
print(f"{label} | prefill {pf:.0f} tok/s over {pn} tokens", flush=True)
print(f"{label} | WARM MEAN chat {res['chat']:.1f} code {res['code']:.1f}", flush=True)
