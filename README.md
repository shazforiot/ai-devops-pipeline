# AI DevOps pipeline: GitHub Actions + Docker + Kubernetes + Argo CD + AI 🚀🤖

A complete, hands-on delivery pipeline you run on your own machine:

1. **Push code** → GitHub Actions **tests** it, **builds** a Docker image and **scans** it for vulnerabilities (Trivy).
2. On a pull request, an **AI reviews** the change and posts a comment: summary, risks, security, verdict.
3. **Merge** → CI pushes the image to GitHub's registry and changes one line in Git. **Argo CD** sees it and deploys to your local **Kubernetes** cluster.
4. Something breaks? The **AI doctor** in the cluster reads the pod's events and logs and posts the likely cause and fix to **Discord**.

The AI is **free and local by default (Ollama)**. Switch to the **Claude API** or **Codex** with one setting.

> 🎥 Companion to the Thetips4you video *"/ship: AI DevOps Pipeline with Docker, GitHub Actions, Kubernetes"*.

```
 you ──push/PR──> GitHub Actions ──test──build──scan──┬─> AI review ──> comment on the PR
                                                      └─> (main) push image to ghcr.io
                                                            └─> commit new image tag to k8s/app/deployment.yaml
 Argo CD (in your cluster) ──watches Git──> deploys k8s/app ──> shop-api pods
 AI doctor (in your cluster) ──watches pods──> broken? ──> logs + events ──> AI ──> Discord
```

---

## What's inside

```
ai-devops-pipeline/
├── app/app.py, test_app.py        the Shop API (Python standard library) + unit tests
├── Dockerfile                     small image, non-root user
├── .github/workflows/pipeline.yml the whole CI/CD pipeline: test, build, scan, AI review, deploy
├── ai/
│   ├── llm.py                     one ask() function for Ollama, Claude and OpenAI
│   ├── review.py                  builds the review prompt (diff + tests + scan) and the PR comment
│   ├── doctor.py                  the AI doctor that watches your pods
│   ├── kustomization.yaml         Argo CD app "ai-doctor" deploys this folder
│   └── k8s/ollama.yaml, doctor.yaml
├── k8s/
│   ├── app/deployment.yaml, service.yaml   what Argo CD deploys (CI changes only the image line)
│   └── argocd/                    the two Argo CD apps + local UI settings
├── scripts/                       start · check · break · fix · stop   (.sh for Linux/WSL/macOS, .ps1 for Windows)
└── .env.example                   AI provider, keys, Discord (the start script creates .env)
```

## Requirements

| | Minimum | Better |
|---|---|---|
| RAM | 8 GB | 16 GB |
| Disk | 15 GB free | SSD |
| Software | Docker, k3d, kubectl, Git | |
| Accounts | a free GitHub account | a Discord server (for alerts) |

Versions used (checked November 2026): k3d 5.9.0, Argo CD 3.6.1, Ollama 0.40.16, Trivy action 0.36.0, Python 3.13.

---

## Step 0 · Install the tools

**Windows 10/11**
1. WSL2 once: PowerShell **as Administrator** → `wsl --install`, then reboot.
2. Install **Docker Desktop**, keep *Settings → General → Use the WSL 2 based engine* on, start it.
3. In PowerShell:
   ```powershell
   winget install k3d.k3d
   winget install Kubernetes.kubectl
   winget install Git.Git
   ```
   (Close and reopen PowerShell afterwards.)

**Linux / WSL2 (Ubuntu)**
```bash
curl -fsSL https://get.docker.com | sh && sudo usermod -aG docker $USER     # then log out and in again
curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && sudo install kubectl /usr/local/bin/
```

**macOS**: Docker Desktop, then `brew install k3d kubectl`.

Check:
```bash
docker --version && k3d version && kubectl version --client
```

## Step 1 · Fork, then clone YOUR fork

CI needs to push to *your* repository, and Argo CD watches *your* repository, so work on a fork:

1. Open **https://github.com/shazforiot/ai-devops-pipeline** → **Fork** → **Create fork**.
2. In your fork: **Actions** tab → **I understand my workflows, go ahead and enable them**.
3. Clone it:
   ```bash
   git clone https://github.com/<your-user>/ai-devops-pipeline.git
   cd ai-devops-pipeline
   ```
   (Or **Code → Download ZIP** to just read the files. To run the pipeline you need the clone.)

## Step 2 · Start everything (one command)

**Windows (PowerShell)**
```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned    # once, if scripts are blocked
.\scripts\start.ps1
```
**Linux / WSL / macOS**
```bash
./scripts/start.sh
```

The script:
1. creates `.env` from `.env.example`,
2. creates a local Kubernetes cluster called `aidevops` (k3s in Docker, via k3d),
3. builds the first app image on your machine and loads it into the cluster,
4. installs Argo CD and opens its UI on **http://localhost:9080**,
5. stores your AI settings as a Kubernetes secret (never in Git),
6. creates two Argo CD apps that watch **your fork**: `shop` (k8s/app) and `ai-doctor` (ai/),
7. prints the Argo CD password.

First run: about 10 minutes (images + the AI model, ~3 GB in total). Then check:
```bash
./scripts/check.sh            # Windows: .\scripts\check.ps1
```
You should see both Argo CD apps **Synced / Healthy**, 2 `shop-api` pods, `ollama` and `ai-doctor` running, and the app on **http://localhost:8080**.

## Step 3 · Open Argo CD

**http://localhost:9080**, user `admin`, password from the start script. Click **shop** to see the tree: deployment → replica set → 2 pods.

## Step 4 · Open a pull request → tests, scan and AI review

```bash
git checkout -b better-home
# change something, for example the <h1> text in app/app.py
git commit -am "Friendlier home page"
git push -u origin better-home
```
On GitHub: **Compare & pull request** → **Create pull request**. Open the **Actions** tab: `test` → `build` (with the Trivy scan) → `ai-review`.
After 2–4 minutes the **🤖 AI review** comment appears on the pull request. (Ollama runs on the free GitHub runner's CPU, so it's not instant.)

> The AI only advises. You decide whether to merge.

## Step 5 · Merge → automatic deployment

Click **Merge pull request**. On `main` the pipeline:
1. pushes the image to `ghcr.io/<your-user>/ai-devops-pipeline:sha-xxxxxxx`,
2. commits `deploy: sha-xxxxxxx` (one changed line in `k8s/app/deployment.yaml`).

**First time only: make the image public**, so your cluster can download it without a password:
GitHub → your profile → **Packages** → **ai-devops-pipeline** → **Package settings** → **Change visibility** → **Public**.
(New packages on ghcr.io start private.)

Within a minute Argo CD syncs (or click **Refresh**). New pods roll out; `http://localhost:8080/version` shows the new tag.

## Step 6 · Discord + break it on purpose

1. Discord: **Server Settings → Integrations → Webhooks → New Webhook → Copy Webhook URL**.
2. Paste it into `.env` after `DISCORD_WEBHOOK_URL=` and run the start script again.
3. Break the app (this removes its database setting in Git and pushes):
   ```bash
   ./scripts/break.sh         # Windows: .\scripts\break.ps1
   kubectl get pods -n shop -w
   ```
   Argo CD deploys the change, the new pods crash (`CrashLoopBackOff`), and within a minute or two the AI doctor posts
   **🩺 shop-api-… is CrashLoopBackOff** with the cause, the fix and a command to check. Without Discord:
   `kubectl logs -n ai deploy/ai-doctor -f`.
   (The old pods keep serving traffic meanwhile: Kubernetes only replaces them when the new ones are ready.)
4. Fix it (reverts that commit; Argo CD rolls back):
   ```bash
   ./scripts/fix.sh           # Windows: .\scripts\fix.ps1
   ```

---

## Use the Claude API or Codex instead of Ollama

The pipeline has two AI jobs. Switch each one independently.

### PR review in GitHub Actions
In your fork: **Settings → Secrets and variables → Actions**.

| AI | Variables tab | Secrets tab |
|---|---|---|
| Ollama (default) | nothing, or `AI_MODEL` = e.g. `qwen2.5-coder:7b` | nothing |
| Claude API | `AI_PROVIDER` = `claude` (optional `AI_MODEL`, default `claude-sonnet-5-5`) | `ANTHROPIC_API_KEY` |
| Codex | `AI_PROVIDER` = `codex` (optional `AI_MODEL`; empty = Codex picks) | `OPENAI_API_KEY` |

Codex runs through the official [`openai/codex-action`](https://github.com/openai/codex-action) in **read-only** mode: it can read the checkout but not change files or reach the network.
Want Claude to do a deeper, agentic review instead? Swap the step for the official [`anthropics/claude-code-action`](https://github.com/anthropics/claude-code-action).

### AI doctor in the cluster
Edit `.env`, then run the start script again:
```bash
AI_PROVIDER=claude          # ANTHROPIC_API_KEY=sk-ant-...
AI_PROVIDER=openai          # OPENAI_API_KEY=sk-...  and  AI_MODEL=<an OpenAI model name>
```
With Claude or OpenAI you can delete Ollama from the cluster to save ~3 GB of RAM: remove `k8s/ollama.yaml` from `ai/kustomization.yaml` and push.

**Costs and privacy:** Ollama is free and nothing leaves your machine/runner. Claude and OpenAI bill per token (a review here is a few thousand tokens), and your code diff and pod logs are sent to that provider.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `port is already allocated` (8080 or 9080) | Something else uses the port. Stop it, or change `-p "8080:30080@server:0"` in the start script. |
| Actions don't run in your fork | **Actions** tab → enable workflows (forks start with Actions off). |
| `deploy` job: `Permission denied` / 403 on push | Fork **Settings → Actions → General → Workflow permissions → Read and write permissions**. |
| Pods `ImagePullBackOff` after the first merge | The ghcr.io package is still private. Make it public (Step 5). The AI doctor will tell you the same. |
| Argo CD app `Unknown` / repo error | Argo CD watches the URL of `git remote get-url origin`. It must be your **public** fork. Re-run start after fixing. |
| AI review step times out | The runner is CPU only. Use a smaller model (`AI_MODEL=qwen2.5-coder:1.5b`) or switch to Claude/Codex. |
| AI doctor says "model not ready yet" | First start downloads the model (~2 GB). Watch `kubectl logs -n ai deploy/ai-doctor -f`. |
| `ai-doctor` app OutOfSync: namespace "shop" not found | Run the start script again (it creates the namespaces). |
| Windows: `start.ps1 cannot be loaded` | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
| Machine gets slow | Give Docker Desktop more memory (Settings → Resources), or use Claude/Codex and remove Ollama. |

## Stop / reset

```bash
./scripts/stop.sh            # stop the cluster, keep everything     (Windows: .\scripts\stop.ps1)
./scripts/stop.sh --reset    # delete the cluster                    (Windows: .\scripts\stop.ps1 -Reset)
```

## Security notes

- `.env` holds your API keys and webhook; it is in `.gitignore`. Keys go to Kubernetes as a secret and to GitHub as **Actions secrets**, never into files in Git.
- The AI doctor has **read-only** access to the `shop` namespace only (pods, logs, events). It sends environment variable **names**, never values, to the AI.
- The AI reviews and diagnoses; it never merges, deploys or changes the cluster. Small local models make mistakes: treat the output as a second opinion.
- Pull requests from *other people's* forks don't get your secrets (GitHub's rule), so Claude/Codex reviews only run on your own branches.
- Everything listens on `localhost`. Don't expose ports 8080/9080 to the internet.

## Credits & licence

- Demo files: MIT licence (see `LICENSE`).
- [Argo CD](https://github.com/argoproj/argo-cd) (Apache 2.0), [k3d](https://github.com/k3d-io/k3d) (MIT) / [k3s](https://github.com/k3s-io/k3s) (Apache 2.0), [Ollama](https://github.com/ollama/ollama) (MIT), [Trivy](https://github.com/aquasecurity/trivy) (Apache 2.0), [openai/codex-action](https://github.com/openai/codex-action), [anthropics/claude-code-action](https://github.com/anthropics/claude-code-action). Models keep their own licences (Llama 3.2 Community License, Qwen2.5-Coder Apache 2.0).
