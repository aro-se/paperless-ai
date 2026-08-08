# paperless-ai auf M920Q1

Ergänzt Paperless-ngx um KI-gestützte Metadaten (Titel, Korrespondent, Datum,
Dokumenttyp). Das Modell läuft **lokal** auf der RTX 5080 des Windows-Rechners
per Ollama — es verlässt kein Dokument das Haus.

## Aufbau

```
Paperless-ngx (M920Q1)  ──paperless-net──  paperless-ai (M920Q1)
                                                  │  LAN
                                                  ▼
                                     Ollama + RTX 5080 (Windows, .37)
```

`paperless-ai` erreicht Paperless intern über `paperless-webserver-1:8000`,
deshalb muss Paperless **nicht** ins LAN geöffnet werden (lauscht weiterhin
nur auf `127.0.0.1:8000`).

## Bewusste Entscheidungen

- **`restart: "no"`** — der Container ist der Ein/Aus-Schalter für Stapelläufe
  und soll nach einem Reboot nicht von selbst die Windows-Kiste anfunken.
- **Ollama ohne Autostart**, `OLLAMA_KEEP_ALIVE=30s` — das Modell belegt rund
  10,7 GB VRAM und gibt sie nach 30 s wieder frei. Sonst fehlen sie beim Zocken.
- **Firewall auf dem Windows-Rechner** lässt Port 11434 nur von
  `192.168.178.99` und `.100` zu. Ollama hat keine Authentifizierung.
  Achtung: Der Ollama-Installer legt eine zu weite Regel für `ollama.exe` an —
  die muss weg, sonst ist der Port für das ganze LAN offen.

## Betrieb

Stapellauf vom Windows-Rechner aus:

```powershell
.\paperless-ai-batch.ps1
```

Startet Ollama, startet den Container, wartet bis nichts mehr passiert,
fährt beides wieder herunter.

## Konfiguration

Liegt in `data/.env` (nicht versioniert, enthält den Paperless-API-Token).
Die inhaltlich relevanten Schalter:

| Variable | Wert | Wirkung |
|---|---|---|
| `RESTRICT_TO_EXISTING_TAGS` | `yes` | verwirft Tags außerhalb des Wortschatzes |
| `RESTRICT_TO_EXISTING_DOCUMENT_TYPES` | `yes` | dito für Dokumenttypen |
| `RESTRICT_TO_EXISTING_CORRESPONDENTS` | `no` | neue Absender dürfen entstehen |
| `SYSTEM_PROMPT` | siehe `prompt.txt` | steuert Titel, Korrespondent, Datum |

`USE_PROMPT_TAGS` / `PROMPT_TAGS` sind für den Ollama-Pfad **nicht
implementiert** (nur azure/openai/custom) — der Schalter wirkt hier nicht.
