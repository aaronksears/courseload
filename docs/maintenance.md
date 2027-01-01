# Maintenance guide

[Back to the README](../README.md)

- [Update](#update)
- [Back up](#back-up)
- [Move to a new machine](#move-to-a-new-machine)
- [Stop and start](#stop-and-start)
- [Add another person](#add-another-person)
- [Reset a password](#reset-a-password)
- [Troubleshooting](#troubleshooting)

Run the commands from the project folder. On a Linux server, run them as root or with
`sudo`.

## Update

**On a Linux server with the updater:** go to **Settings > Server > App updates** and click
**Update now**. It backs up the database first, and goes back to the old version if the
new one doesn't start. To set it up, see
[Turn on updates from the app](deployment.md#4-turn-on-updates-from-the-app).

**Everywhere else:** [back up](#back-up) first, then run:

```bash
git pull
docker compose up -d --build homework-tracker
```

## Back up

**Settings > Server** shows free disk space, the last backup and whether the Cloudflare
Tunnel is connected, for the app's owner. The app copies the database to `data/backups`
every night (the last 14 are kept, `BACKUP_KEEP_NIGHTLY` changes that) and has a **Back up
now** button. Those copies hold the database only, not recordings, files or handwritten pages, so keep a full
backup too:

Everything you've added is in the `data` folder: the database, uploaded files and the
updater's own database backups. This stops the app briefly and saves a dated copy in your
home folder:

```bash
docker compose stop homework-tracker
tar --exclude=data/update -czf ~/courseload-data-$(date +%F).tar.gz data
docker compose start homework-tracker
```

Keep a copy on another device, and treat it as private. GitHub doesn't back up your data,
and the updater's backups don't include uploaded files. On Proxmox, a scheduled backup of
the whole container covers everything.

**Backups hold your keys.** The database, and so every backup of it, contains your Claude
API key, Canvas token and calendar feed links as plain text (passwords are scrambled).
Anyone with a copy can use them. If one gets out, delete the Claude key in the Anthropic
Console and the token in Canvas, reset your calendar feed links where the school site
allows it, and add the new ones in **Settings**.

## Move to a new machine

1. On the **old** machine, make a [backup](#back-up), then run `docker compose stop`.
2. Copy the backup file to the new machine with a USB drive, `scp` or similar. Never add
   it to GitHub.
3. On the **new** machine, follow the [README](../README.md#getting-started) or the
   [deployment guide](deployment.md) until the app is running.
4. In the new project folder, load the backup. This replaces any data already there.

   ```bash
   docker compose stop homework-tracker
   tar -xzf /path/to/courseload-data.tar.gz
   docker compose start homework-tracker
   ```

Accounts and passwords come with the data. Everyone has to sign in again unless you also
copy `SECRET_KEY` from the old `.env`.

## Stop and start

```bash
docker compose stop
docker compose start
```

## Add another person

1. Have them open the app and click **Request an account**.
2. In **Settings > Account and family** (**Settings > Family and account requests** on the
   iPhone), click **Approve**. A dot on the Settings button shows when someone is waiting,
   and browsers you've turned notifications on for get one.
3. They log in with the username and password they chose.

Requests can't see or do anything until you approve them, and at most 10 can wait at once.
To let people create accounts without asking, set `ALLOW_REGISTRATION=true` in `.env` and
run `docker compose up -d homework-tracker`.

### Share your Claude key and Mac with family

Tick **Add to my family** when you approve someone, or invite an existing account from the
**Family** card. An invited person has to accept.

- **Claude:** their requests use your key and come off your credit, unless they save their
  own key, and Settings > Claude tells them so before they add one. They never see yours. Settings > Claude shows what each person has cost.
- **Transcription:** your Mac app transcribes their recordings along with yours, oldest
  first. You stay signed in as yourself. It downloads the audio, sends the transcript to
  their account and deletes its copy.
- **Privacy:** everything else stays separate. You see the titles of recordings in your
  Mac's line, but can't open them in the app.

Either of you can end it from the same card. Anything already sent to Claude still finishes.

## Reset a password

There's no reset email. Change the username and password in this command and run it, then
pick a new password in **Settings** once you're in:

```bash
docker compose exec -T homework-tracker python - <<'PY'
from app import models
from app.auth import hash_password
from app.database import SessionLocal

db = SessionLocal()
user = db.query(models.User).filter(models.User.username == "theirusername").first()
if user is None:
    print("No user with that username")
else:
    user.password_hash = hash_password("a-temporary-password")
    db.commit()
    print("Password changed")
PY
```

## Troubleshooting

| Problem | What to try |
| --- | --- |
| "Cannot connect to the Docker daemon" | Open Docker Desktop and wait for it to finish starting. On a server, run `systemctl start docker`. |
| The page doesn't load | Run `docker compose ps`, then `docker compose logs homework-tracker` to read the error. |
| "port is already allocated" | Something else is using port 8000. Create the [override file](deployment.md#reach-it-from-other-devices-at-home) with `"127.0.0.1:8001:8000"` as the port, start the app again and open port 8001. |
| It works on that machine but not on others | See [Reach it from other devices at home](deployment.md#reach-it-from-other-devices-at-home). |
| The update says files were edited on the server | Run `git status` to see which ones. Move port changes to the [override file](deployment.md#reach-it-from-other-devices-at-home), then undo the edit. |
| The update never starts | Run `sudo bash scripts/install-updater.sh` again, then check `data/update/update.log`. |
| The `homework-tracker-tunnel` container keeps restarting | Check `TUNNEL_TOKEN` in `.env`. If you don't use the tunnel, run `docker compose stop cloudflared`. |
| The web address doesn't load | Check that the tunnel is **Healthy** in Cloudflare and its service is `http://homework-tracker:8000`. |
| Docker fails inside the Proxmox container | Run the `pct set` command from the [deployment guide](deployment.md#1-create-the-container) again on the host, then `pct stop` and `pct start`. |
| CourseLoad's Mac notifications show a blank icon | macOS saved a blank icon for the app. Clear its icon cache with `sudo rm -rf /Library/Caches/com.apple.iconservices.store`, then restart the Mac. The cache rebuilds itself. |
