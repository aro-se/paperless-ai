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

## Firewall-Falle beim Ollama-Start (Windows)

Wenn Windows beim Start von `ollama.exe` den Firewall-Dialog zeigt, ist
**keine der beiden Schaltflächen richtig**:

- „Zugriff zulassen" legt Regeln an, die *jeden Port von jeder Adresse*
  erlauben. Die Windows-Firewall ist additiv — damit ist Ollama für das
  gesamte LAN offen, und jede engere Regel wird überstimmt.
- „Abbrechen" legt **Blockregeln** an. Blockregeln schlagen Erlaubnisregeln,
  also ist der Port danach für alles dicht, auch für die erlaubten Server.
  Symptom: `connect ETIMEDOUT 192.168.178.37:11434` im paperless-ai-Log,
  Endlosschleife `Retrying configuration (attempt n/60)`, und die
  paperless-ai-Oberfläche lädt nicht.

Lösung: den Dialog gar nicht erst entstehen lassen. Es müssen genau diese
zwei Regeln existieren, beide auf die Server beschränkt:

```powershell
New-NetFirewallRule -DisplayName "Ollama API (nur M920Q)" `
  -Direction Inbound -Protocol TCP -LocalPort 11434 `
  -RemoteAddress 192.168.178.99,192.168.178.100 -Action Allow -Profile Private

New-NetFirewallRule -DisplayName "Ollama Programm (nur M920Q)" `
  -Direction Inbound -Program "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe" `
  -Protocol TCP -LocalPort 11434 `
  -RemoteAddress 192.168.178.99,192.168.178.100 -Action Allow -Profile Private
```

Die Programmregel ist der Grund, warum der Dialog ausbleibt.

Prüfen lässt sich das Ergebnis nur empirisch — die Regelliste sieht auch dann
richtig aus, wenn eine Blockregel alles überstimmt:

```bash
ssh m920q  "curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://192.168.178.37:11434/api/version"  # 200
ssh pi     "curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://192.168.178.37:11434/api/version"  # muss scheitern
```
