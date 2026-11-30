"""AI doctor: watches the app's pods in Kubernetes. When one breaks, it reads the evidence,
asks the AI what went wrong, and posts the diagnosis to Discord (and to its own log).

Runs inside the cluster (ai/k8s/doctor.yaml). Talks to the Kubernetes API with its service account:
read-only access to pods, pod logs and events in the "shop" namespace, nothing else.

Settings (from the ai-settings secret the start script creates from your .env):
  WATCH_NAMESPACE      default shop
  DISCORD_WEBHOOK_URL  optional; without it the diagnosis is only printed (kubectl logs -n ai deploy/ai-doctor)
  AI_PROVIDER / AI_MODEL / keys   see ai/llm.py
"""
import json
import os
import ssl
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import llm  # noqa: E402

NS = os.environ.get("WATCH_NAMESPACE", "shop")
EVERY = int(os.environ.get("CHECK_EVERY_SECONDS", "15"))
QUIET = int(os.environ.get("REPEAT_AFTER_SECONDS", "900"))          # don't repeat the same diagnosis for 15 minutes
BROKEN = {"CrashLoopBackOff", "ImagePullBackOff", "ErrImagePull", "CreateContainerConfigError", "RunContainerError", "OOMKilled", "Error"}
SA = "/var/run/secrets/kubernetes.io/serviceaccount"

SYSTEM = """You are an on-call Kubernetes engineer. You get the status, events and logs of ONE broken pod.
Reply in at most 90 words, plain text, exactly three lines:
Cause: <the most likely root cause, quoting the log or event that proves it>
Fix: <the concrete change, e.g. which file or setting to change>
Check: <one kubectl command to confirm>
Only use facts from the input. If the evidence is not enough, say what is missing."""


def say(fields):
    print(json.dumps(fields, ensure_ascii=False), flush=True)


class Kube:
    """Tiny read-only Kubernetes API client (standard library only)."""
    def __init__(self):
        self.base = "https://%s:%s" % (os.environ["KUBERNETES_SERVICE_HOST"], os.environ["KUBERNETES_SERVICE_PORT"])
        self.token = open(SA + "/token").read().strip()
        self.ctx = ssl.create_default_context(cafile=SA + "/ca.crt")

    def get(self, path, raw=False):
        req = urllib.request.Request(self.base + path, headers={"Authorization": "Bearer " + self.token})
        with urllib.request.urlopen(req, context=self.ctx, timeout=20) as r:
            body = r.read().decode(errors="replace")
        return body if raw else json.loads(body)


def problem(pod):
    """(container, reason, restarts) if a container of this pod is broken, else None."""
    for cs in pod.get("status", {}).get("containerStatuses", []) or []:
        st = cs.get("state", {})
        last = cs.get("lastState", {}).get("terminated", {})
        reason = (st.get("waiting") or {}).get("reason") or (st.get("terminated") or {}).get("reason")
        if reason in BROKEN or (cs.get("restartCount", 0) >= 2 and last.get("reason") in BROKEN):
            return cs["name"], reason or last.get("reason"), cs.get("restartCount", 0)
    return None


def evidence(kube, pod, container, reason, restarts):
    name = pod["metadata"]["name"]
    spec = next((c for c in pod["spec"]["containers"] if c["name"] == container), {})
    env_names = [e["name"] for e in spec.get("env", [])]                      # names only: values may be secrets
    ev = kube.get("/api/v1/namespaces/%s/events?fieldSelector=%s" % (NS, urllib.parse.quote("involvedObject.name=" + name)))
    events = ["%s %s: %s" % (e.get("type"), e.get("reason"), e.get("message", "")[:200]) for e in ev.get("items", [])][-8:]
    logs = ""
    for previous in ("true", "false"):                                         # the crashed run first, then the current one
        try:
            logs = kube.get("/api/v1/namespaces/%s/pods/%s/log?container=%s&tailLines=30&previous=%s" % (NS, name, container, previous), raw=True)
            if logs.strip(): break
        except Exception:
            continue
    return "\n".join([
        "Pod: %s/%s   container: %s" % (NS, name, container),
        "Status: %s   restarts: %s" % (reason, restarts),
        "Image: %s" % spec.get("image"),
        "Environment variables set (names only): %s" % (", ".join(env_names) or "none"),
        "Events:", *(events or ["(none)"]),
        "Last log lines:", (logs.strip()[-3000:] or "(no logs)"),
    ])


def post_discord(title, text):
    url = os.environ.get("DISCORD_WEBHOOK_URL", "").strip()
    if not url:
        return
    body = {"username": "AI doctor", "embeds": [{"title": title[:250], "description": text[:3900], "color": 15105570}]}
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json", "User-Agent": "ai-doctor"})
    try:
        urllib.request.urlopen(req, timeout=20).read()
    except Exception as e:                                                     # never crash the doctor because of Discord
        say({"level": "warning", "msg": "discord post failed", "error": str(e)})


def owner(pod):
    """group pods of the same rollout: a crash in 3 replicas is one diagnosis, not three"""
    refs = pod["metadata"].get("ownerReferences") or [{}]
    return refs[0].get("name") or pod["metadata"]["name"]


def main():
    kube = Kube()
    say({"level": "info", "msg": "ai-doctor started", "watching": NS, "ai": llm.label()})
    seen, ready = {}, False
    while True:
        if not ready:                                   # Ollama: download the model once (first start: a few minutes)
            try:
                llm.ensure_model(); ready = True
                say({"level": "info", "msg": "AI model ready", "ai": llm.label()})
            except BaseException as e:
                say({"level": "warning", "msg": "model not ready yet, retrying", "error": str(e)[:200]})
                time.sleep(EVERY); continue
        try:
            for pod in kube.get("/api/v1/namespaces/%s/pods" % NS).get("items", []):
                p = problem(pod)
                if not p:
                    continue
                key = (owner(pod), p[1])
                if time.time() - seen.get(key, 0) < QUIET:
                    continue
                seen[key] = time.time()
                info = evidence(kube, pod, *p)
                answer = llm.ask(SYSTEM, info, max_tokens=300)
                title = "🩺 %s is %s" % (pod["metadata"]["name"], p[1])
                say({"level": "error", "msg": "diagnosis", "pod": pod["metadata"]["name"], "reason": p[1], "ai": llm.label(), "diagnosis": answer})
                post_discord(title, answer + "\n\n_" + llm.label() + " · advice only_")
        except BaseException as e:
            if isinstance(e, KeyboardInterrupt):
                raise
            say({"level": "warning", "msg": "check failed", "error": str(e)[:300]})
        time.sleep(EVERY)


if __name__ == "__main__":
    main()
