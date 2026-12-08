# Publishing this repo

`git` is already initialised and the first commit is made. SSH auth to GitHub works on this box as
`blackttc55`, but **no API token is present**, so the repository itself has to be created once. Pick
one:

## Option A — GitHub CLI (already installed)

```bash
gh auth login          # interactive once, choose GitHub.com → SSH
gh repo create blackttc55/qwen4-35b-a3b-on-a-tesla-p100 --public --source=. --remote=origin --push
```

Then turn the styled page on (the landing page is `docs/index.html`):

```bash
gh api -X POST repos/blackttc55/qwen4-35b-a3b-on-a-tesla-p100/pages \
  -f "source[branch]=main" -f "source[path]=/docs"
# → https://blackttc55.github.io/qwen4-35b-a3b-on-a-tesla-p100/
```

## Option B — create it in the browser, then push

1. <https://github.com/new> → name `qwen4-35b-a3b-on-a-tesla-p100`, public, **no** README/license.
2. Then:

```bash
cd ~/Projects/qwen4-p100-page
git remote add origin git@github.com:blackttc55/qwen4-35b-a3b-on-a-tesla-p100.git
git push -u origin main
```

3. Settings → Pages → Source: *Deploy from a branch* → branch `main`, folder `/docs` → Save.

## Different repo name?

The `docs/index.html` file links by absolute URL. If the repo name differs, update those links:

```bash
sed -i 's#qwen4-35b-a3b-on-a-tesla-p100#<new-name>#g' docs/index.html
```
