# paperless-ai with a local LLM

AI-assisted metadata for my self-hosted [Paperless-ngx](https://docs.paperless-ngx.com)
archive: title, correspondent, date and document type are suggested by
[paperless-ai](https://github.com/clusterzx/paperless-ai). The model (Gemma 3 12B)
runs **locally** via [Ollama](https://ollama.com) on the RTX 5080 of my desktop PC,
so no document ever leaves the house.

This repo holds the deployment, the batch script and the lessons learned — not
paperless-ai itself.

## Setup

```
Paperless-ngx (home server)  ── docker network ──  paperless-ai (home server)
                                                         │  LAN
                                                         ▼
                                          Ollama + RTX 5080 (Windows desktop)
```

paperless-ai talks to Paperless over the internal Docker network, so Paperless
doesn't have to be exposed on the LAN at all.

## Design decisions

- **`restart: "no"`** – the container is the on/off switch for batch runs. It must
  not come back on its own after a reboot and start hitting the desktop PC.
- **Ollama does not autostart**, and `OLLAMA_KEEP_ALIVE=30s` – the model takes about
  10.7 GB of VRAM and gives it back 30 seconds after the last request. Otherwise it
  would be missing when I want to play a game.
- **Ollama has no authentication**, so the Windows firewall only allows port 11434
  from the two home servers. See the trap below — the installer gets this wrong.

## Running a batch

From the Windows desktop:

```powershell
.\paperless-ai-batch.ps1             # full run
.\paperless-ai-batch.ps1 -KeepOllama # leave Ollama running afterwards
.\paperless-ai-batch.ps1 -StopOnly   # just shut everything down
```

It starts Ollama, waits for the API, starts the container on the server, follows the
progress until nothing has happened for a few minutes, then stops the container and
Ollama again so the VRAM is free.

## Configuration

Lives in `data/.env` (not committed – it contains the Paperless API token). The
switches that matter for the results:

| Variable | Value | Effect |
|---|---|---|
| `RESTRICT_TO_EXISTING_TAGS` | `yes` | drops tags that are not in my vocabulary |
| `RESTRICT_TO_EXISTING_DOCUMENT_TYPES` | `yes` | same for document types |
| `RESTRICT_TO_EXISTING_CORRESPONDENTS` | `no` | new senders may be created |
| `SYSTEM_PROMPT` | custom | steers title, correspondent and date |

`USE_PROMPT_TAGS` / `PROMPT_TAGS` are **not implemented for the Ollama backend**
(only for Azure, OpenAI and custom endpoints) – setting them has no effect here.

## The Windows firewall trap when starting Ollama

When Windows shows its firewall dialog the first time `ollama.exe` starts, **neither
button is right**:

- **"Allow access"** creates rules that allow *any port from any address*. Windows
  firewall rules are additive, so Ollama is now open to the whole LAN and every
  narrower rule is overruled.
- **"Cancel"** creates **block rules**. Block beats allow, so the port is now closed
  for everything, including the servers that should reach it. Symptom: `connect
  ETIMEDOUT <desktop-ip>:11434` in the paperless-ai log, an endless
  `Retrying configuration (attempt n/60)` loop, and the paperless-ai UI never loads.

The fix is to make sure the dialog never appears. Exactly these two rules must exist,
both limited to the servers:

```powershell
New-NetFirewallRule -DisplayName "Ollama API (servers only)" `
  -Direction Inbound -Protocol TCP -LocalPort 11434 `
  -RemoteAddress <server-1-ip>,<server-2-ip> -Action Allow -Profile Private

New-NetFirewallRule -DisplayName "Ollama program (servers only)" `
  -Direction Inbound -Program "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe" `
  -Protocol TCP -LocalPort 11434 `
  -RemoteAddress <server-1-ip>,<server-2-ip> -Action Allow -Profile Private
```

The program rule is what keeps the dialog from appearing.

The rule list looks correct even when a block rule is overruling everything, so the
only reliable check is an empirical one – from an allowed and from a not-allowed
machine:

```bash
# from a server: expect 200
curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://<desktop-ip>:11434/api/version
# from any other machine: must fail
curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://<desktop-ip>:11434/api/version
```
