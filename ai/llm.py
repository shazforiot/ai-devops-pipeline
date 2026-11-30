"""One function, three AI providers: ask(system, prompt) -> text.

Pick the provider with environment variables (no code changes needed):
  AI_PROVIDER = ollama   (default: free, local, no API key)
                claude   (Claude API: needs ANTHROPIC_API_KEY)
                openai   (OpenAI API, the models behind Codex: needs OPENAI_API_KEY and AI_MODEL)
  AI_MODEL    = model name. Defaults: ollama -> llama3.2:3b, claude -> claude-sonnet-5-5, openai -> (set it yourself)
  OLLAMA_URL  = where Ollama listens. Default http://localhost:11434 (CI) ; in the cluster: http://ollama.ai:11434

Standard library only, so it runs in a stock python image and on any CI runner.
(In GitHub Actions, "codex" is handled by the official openai/codex-action instead: see .github/workflows/pipeline.yml)
"""
import json
import os
import urllib.request

DEFAULT_MODEL = {"ollama": "llama3.2:3b", "claude": "claude-sonnet-5-5", "openai": ""}


def settings():
    provider = (os.environ.get("AI_PROVIDER") or "ollama").strip().lower()
    if provider == "codex":               # same key and models as the OpenAI API
        provider = "openai"
    if provider not in DEFAULT_MODEL:
        raise SystemExit("AI_PROVIDER must be ollama, claude, openai or codex (got %r)" % provider)
    model = (os.environ.get("AI_MODEL") or DEFAULT_MODEL[provider]).strip()
    if not model:
        raise SystemExit("Set AI_MODEL to an OpenAI model name (see platform.openai.com/docs/models)")
    return provider, model


def _post(url, body, headers, timeout):
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json", **headers})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        raise SystemExit("%s answered HTTP %s: %s" % (url, e.code, e.read().decode()[:400]))


def ask(system, prompt, max_tokens=700, timeout=600):
    provider, model = settings()
    if provider == "ollama":
        url = os.environ.get("OLLAMA_URL", "http://localhost:11434").rstrip("/") + "/api/chat"
        r = _post(url, {"model": model, "stream": False, "options": {"temperature": 0.2, "num_predict": max_tokens},
                        "messages": [{"role": "system", "content": system}, {"role": "user", "content": prompt}]}, {}, timeout)
        return r["message"]["content"].strip()
    if provider == "claude":
        key = os.environ.get("ANTHROPIC_API_KEY") or exit_missing("ANTHROPIC_API_KEY")
        r = _post("https://api.anthropic.com/v1/messages",
                  {"model": model, "max_tokens": max_tokens, "system": system, "messages": [{"role": "user", "content": prompt}]},
                  {"x-api-key": key, "anthropic-version": "2023-06-01"}, timeout)
        return "".join(b.get("text", "") for b in r["content"]).strip()
    key = os.environ.get("OPENAI_API_KEY") or exit_missing("OPENAI_API_KEY")
    r = _post("https://api.openai.com/v1/responses",
              {"model": model, "instructions": system, "input": prompt, "max_output_tokens": max_tokens},
              {"Authorization": "Bearer " + key}, timeout)
    return "".join(c.get("text", "") for o in r.get("output", []) if o.get("type") == "message" for c in o.get("content", [])).strip()


def ensure_model():
    """Ollama only: download the model if it is not there yet (first start takes a few minutes)."""
    provider, model = settings()
    if provider != "ollama":
        return
    base = os.environ.get("OLLAMA_URL", "http://localhost:11434").rstrip("/")
    _post(base + "/api/pull", {"model": model, "stream": False}, {}, 1800)


def label():
    provider, model = settings()
    return "%s · %s" % (provider, model)


def exit_missing(name):
    raise SystemExit("%s is not set. Add it as a secret (GitHub: Settings → Secrets and variables → Actions)." % name)
