# RustTalk-Server-Egg für Pelican

Ein [Pelican Panel](https://pelican.dev)-Egg, das einen eigenen [RustTalk](https://github.com/rusttalkcrew/rusttalk-next)-Server
startet. Inoffiziell und für den privaten Gebrauch. Das offizielle Setup ist `deploy/docker-compose.yml` im RustTalk-Repo.

| Datei | Wofür |
|---|---|
| `egg-rusttalk.json` | Das Egg (Format `PLCN_v3`, aktuelles Pelican) |
| `egg-rusttalk-plcn_v2.json` | Gleicher Inhalt für ältere Pelican-Versionen |
| `src/install.sh`, `src/start.sh` | Install- und Startskript, im Egg eingebettet |
| `src/build-egg.ps1` | Baut beide JSON-Dateien aus `src/` neu (nach jeder Änderung ausführen) |

## Was das Egg macht

Ein Container mit drei Programmen:

- **Caddy 2.11.4**: HTTPS auf dem Hauptport. Leitet `/v1/*` an die API und `/rtc` an LiveKit weiter.
- **LiveKit 1.13.11**: Sprache und Video. Braucht genau **einen** Port, TCP und UDP mit derselben Nummer (keinen Portbereich).
- **RustTalk-API**: Für Server gibt es kein fertiges Release-Binary. Das Install-Skript holt die API deshalb aus dem
  offiziellen Image `ghcr.io/rusttalkcrew/rusttalk-api:<Version>`.

Alle Downloads werden per SHA-256/SHA-512 geprüft. Laufzeit-Image ist `ghcr.io/pelican-eggs/yolks:debian`,
Installer `ghcr.io/pelican-eggs/installers:debian`.

## Importieren

1. In Pelican: **Admin → Eggs → Import**, dann `egg-rusttalk.json` hochladen.
   Meldet ein älteres Panel „The file format is not recognized“, stattdessen `egg-rusttalk-plcn_v2.json` nehmen.
2. Unter **Admin → Nodes → (dein Node) → Allocations** zwei freie Ports anlegen, z. B. `25570` (HTTPS) und `25571` (Sprache).
   Nicht `8080` oder `7880` nehmen, die sind im Container intern belegt.
3. Unter **Admin → Servers → Create** einen Server mit dem Egg „RustTalk Server“ anlegen:
   - Haupt-Allocation ist der HTTPS-Port (z. B. 25570), zusätzliche Allocation der Sprach-Port (z. B. 25571).
   - 512 MB RAM reichen für den Anfang. Disk nach Bedarf, die Dateien der Nutzer liegen in `data/`.
4. In der Firewall bzw. im Router beide Ports öffnen, **den Sprach-Port für TCP und UDP**.

## Variablen

| Variable | Pflicht | Was eintragen |
|---|---|---|
| `RUSTTALK_IP` | ja | Öffentliche IPv4 des Servers (nicht `0.0.0.0`). |
| `RUSTTALK_MEDIA_PORT` | ja | **Genau** die Nummer der zweiten Allocation. Pelican gibt zusätzliche Ports nicht von selbst weiter. |
| `RUSTTALK_VERSION` | ja | Standard `0.12.0`. Zum Updaten ändern und **Reinstall** drücken. |
| `RUSTTALK_DOMAIN` | nein | Leer lassen für den IP-Modus mit eigenem Zertifikat. Siehe Grenzen. |
| `LIVEKIT_API_SECRET` | nein | Leer lassen: Es wird einmal erzeugt und in `data/livekit.secret` gespeichert. |
| Datei-, Nachrichten- und Rate-Limits | nein | Leer heißt: Der Besitzer entscheidet in den Servereinstellungen. |

## Nach dem ersten Start

- Der Server ist fertig, wenn in der Konsole `API listening on port 8080` steht.
- In der Konsole sollte `Voice control link: OK (127.0.0.1)` stehen (siehe „Wie es gebaut ist“).
- Unter **Files** liegt `owner-invite.txt` mit dem Besitzer-Link (`rusttalk://IP:PORT/i/…#…`). Öffne den Link in der App,
  dann bist du Besitzer. Danach verschwindet die Datei. Jeder Neustart ersetzt einen noch nicht eingelösten Code.
  Wer auf dem Pelican-Server Dateizugriff hat, kann den Link sehen. Unterbenutzer deshalb entsprechend einschränken.

## Backup und Updates

- **Backup:** Den Server stoppen, dann `data/` (Datenbank, `server.key`, verschlüsselte Dateien) und `tls/` (Zertifikat) sichern.
  Ohne `tls/` ändert sich der Pin, und alle Apps müssen dem Server neu vertrauen.
- **Update:** `RUSTTALK_VERSION` ändern, dann **Reinstall**. Das ersetzt nur die Programme und `start.sh`, `data/` und `tls/` bleiben.
- **Öffentliche IP geändert?** `tls/` löschen und Reinstall. Danach ist der Pin neu, alte Einladungen gelten nicht mehr.

## Wie es gebaut ist (und warum)

Die API ruft LiveKit fest unter `http://livekit:7880` auf (`services/api/src/voice.rs`). Diesen Namen gibt es nur im
Compose-Netz. Das Install-Skript ersetzt deshalb im API-Binary genau diese eine Adresse durch `http://127.0.1:7880`.
Sie ist gleich lang, und URL-Parser lesen sie als `127.0.0.1`. Das ist mit der `url`-Bibliothek geprüft, die die API nutzt.
Findet das Skript die Adresse nicht genau einmal (etwa in einer künftigen Version), lässt es das Binary unverändert.
Dann versucht `start.sh`, den Namen per `HOSTALIASES` auf den eigenen Container umzubiegen.

Ohne funktionierende Verbindung geht Beitreten und Sprechen trotzdem. Es fehlen aber die Teilnehmerliste, die Moderation
und das Personenlimit pro Kanal. **Außerdem wirft der Server dann niemanden aus einem laufenden Gespräch**, wenn du ihm
das Sprachrecht entziehst, ihm einen Timeout gibst oder den Kanal löschst. Prüf deshalb die Zeile `Voice control link` in der Konsole.

Saubere Lösung wäre eine Umgebungsvariable für die LiveKit-Adresse in der API. Dafür bräuchte es eine Änderung im
RustTalk-Code, mit Issue und PR beim Maintainer.

## Grenzen

1. **Domain mit Let's Encrypt** geht nur, wenn die Haupt-Allocation Port **443** ist. Ohne Port 80 kann Caddy nur die
   TLS-ALPN-Prüfung nutzen, und die kommt auf 443 an. Auf den meisten Pelican-Nodes belegt das Panel 443, dann den IP-Modus nehmen.
2. **Sprache nur über IPv4** (`RUSTTALK_IP`), wie im offiziellen Compose-Setup.
3. **Kein Verzeichnisdienst** (`rusttalk-index`) **und kein Auto-Updater**. Updates laufen per Reinstall.
4. **Nicht offiziell.** Neue RustTalk-Versionen können neue Variablen oder Ports mitbringen. Die Versionen von LiveKit und
   Caddy sind im Install-Skript fest eingetragen, wie im Compose-File.
5. Der interne LiveKit-Port 7880 lauscht auf allen Schnittstellen des Containers, so wie im Compose-Setup.
   Anfragen dort brauchen aber signierte Tokens.
6. **Noch nicht auf einem echten Pelican getestet.** Geprüft ist Folgendes:
   - Das Format passt zum Pelican-Importer.
   - Die Skripte bestehen `bash -n` und ShellCheck (CI).
   - Die erzeugten Konfigurationen sehen richtig aus.
   - Download-URLs und Prüfsummen existieren, ebenso der Binary-Pfad im Image.
   - Der Binary-Patch ändert genau 7 Bytes.
   - Das Binary braucht nur glibc 2.34.

## Lizenz

Apache-2.0, wie RustTalk. Siehe `LICENSE`. RustTalk, LiveKit und Caddy stehen unter ihren eigenen Lizenzen (alle Apache-2.0).
