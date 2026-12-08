import json, os, sys, urllib.request

PORT = int(os.environ.get("PORT", "8082"))
URL = f"http://127.0.0.1:{PORT}/v1/chat/completions"
ntok = int(sys.argv[1]) if len(sys.argv) > 1 else 26000
label = sys.argv[2] if len(sys.argv) > 2 else "pf"

filler = "The quick brown fox jumps over the lazy dog. " * 40 + "\n"
body = "Summarise the following text in one sentence.\n\n"
while len(body) < ntok * 4:
    body += filler
b = json.dumps({"model": "qwen4", "messages": [{"role": "user", "content": body}],
                "max_tokens": 8, "temperature": 0,
                "chat_template_kwargs": {"enable_thinking": False}}).encode()
j = json.load(urllib.request.urlopen(urllib.request.Request(URL, data=b,
    headers={"Content-Type": "application/json"}), timeout=1800))
t = j.get("timings", {})
print(f"{label} | prefill {t.get('prompt_per_second',0):.0f} tok/s over {t.get('prompt_n',0)} tokens", flush=True)
