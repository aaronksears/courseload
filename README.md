# Coursework: Homework Tracker

A self-hosted homework tracker for one or more people. It has a page for each
class, a dashboard with a list and calendar, a drag-and-drop weekly planner,
progress tracking, spreadsheet import, and automatic syncing from Canvas and BYU
Learning Suite.

This README covers everything needed to go from a new machine to a working app.

- [Set it up on your own computer](#set-it-up-on-your-own-computer)
- [Set it up on a Proxmox server](#set-it-up-on-a-proxmox-server)
- [Put it on your own web address](#put-it-on-your-own-web-address)
- [Move your existing data](#move-your-existing-data)
- [Use the app](#use-the-app)
- [Update, back up and stop](#update-back-up-and-stop)
- [Troubleshooting](#troubleshooting)
- [How the project is organized](#how-the-project-is-organized)

## What isn't in this repo

Two things are kept out of GitHub on purpose. A fresh download works without
them, but it starts with no accounts or assignments.

| Not included | What to do |
| --- | --- |
| `.env`, which holds your secret settings | You create it during setup. |
| `data/homework.db`, which holds every account, class and assignment | The app creates an empty one the first time it starts. To keep existing data, see [Move your existing data](#move-your-existing-data). |

## Set it up on your own computer

Use this to run the app on a Mac, Windows or Linux computer.

### 1. Install the tools

You need [Git](https://git-scm.com/downloads) and
[Docker](https://docs.docker.com/get-started/get-docker/). Docker builds and runs
the app, so you don't need to install Python or Node.

- **Mac:** install [Homebrew](https://brew.sh), run `brew install git`, then
  install Docker Desktop from the link above.
- **Windows:** install both from the links above. Run every command in this
  README in **Git Bash**, which comes with Git.
- **Linux:** install both from the links above. Docker's instructions must
  include the Compose plugin.

Open Docker Desktop and wait until it says it's running.

### 2. Download the project

This repo is public, so you don't need a GitHub account.

```bash
git clone https://github.com/aaronksears/homework-tracker.git
cd homework-tracker
```

Run the rest of the commands from inside this `homework-tracker` folder.

### 3. Create your settings file

Run this once. It creates `.env` with a random key that protects logins. Don't skip
it: without your own key, the app uses a default that anyone can read in this repo,
and they could use it to forge a login.

```bash
echo "SECRET_KEY=$(openssl rand -hex 32)" > .env
```

Running it again replaces the whole file and signs everyone out. Keep `.env`
private.

These optional settings can go in `.env` too, one per line:

| Setting | Default | What it does |
| --- | --- | --- |
| `APP_TIMEZONE` | `America/Denver` | Time zone used for Canvas due times |
| `SYNC_INTERVAL_HOURS` | `4` | Hours between automatic syncs; `0` turns them off |
| `UPDATE_ADMINS` | first account | Usernames that can update the app from Settings |
| `TUNNEL_TOKEN` | none | Needed only for [your own web address](#put-it-on-your-own-web-address) |

### 4. Build and start the app

```bash
docker compose up -d --build homework-tracker
```

The first build downloads what it needs, so it takes longer than later ones. A
warning that `TUNNEL_TOKEN` isn't set is fine. Keep `homework-tracker` at the end
of the command: without it, Docker also starts the Cloudflare tunnel, which keeps
restarting if it has no token.

### 5. Open it

Go to <http://localhost:8000> on the same computer, click **Create an account**,
and add your first class.

### Reach it from other devices at home

By default, only the computer running the app can open it. To allow other devices
on your network, change the `ports` line in `docker-compose.yml` from
`"127.0.0.1:8000:8000"` to `"8000:8000"` and run the command from step 4 again.
Then open `http://<that computer's IP address>:8000`. This connection isn't
encrypted, so use it only on a network you trust.

## Set it up on a Proxmox server

Use this to keep the app running all the time in a small Proxmox container.

### 1. Create the container

In the Proxmox web page, click **Create CT** and choose:

- **Template:** Debian 12 or 13
- **Disk:** 8 GB
- **CPU:** 1 or 2 cores
- **Memory:** 1 GB, plus 512 MB of swap
- **Network:** DHCP or a static IP address

Don't start it yet. Docker needs two features turned on first. In the shell of the
Proxmox **host**, replace `105` with your container's ID and run:

```bash
pct set 105 -features nesting=1,keyctl=1
pct start 105
```

### 2. Install Docker and Git

Open the container's console, sign in as root, and run:

```bash
apt update && apt upgrade -y
apt install -y ca-certificates curl git openssl
install -m 0755 -d /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list

apt update
apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
docker run --rm hello-world
```

The last command should print a welcome message from Docker.

### 3. Download, configure and start the app

```bash
git clone https://github.com/aaronksears/homework-tracker.git /opt/homework-tracker
cd /opt/homework-tracker
echo "SECRET_KEY=$(openssl rand -hex 32)" > .env
docker compose up -d --build homework-tracker
```

Check that the app is running:

```bash
docker compose ps
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8000
```

The second command should print `200`. To open the app from your own computer, set
up [your own web address](#put-it-on-your-own-web-address) or
[allow devices on your network](#reach-it-from-other-devices-at-home).

## Put it on your own web address

A Cloudflare Tunnel gives the app an address such as
`https://homework.yourdomain.com` without opening ports on your router. Your
domain must already be on Cloudflare. Cloudflare sometimes renames its menus, so
check [its tunnel guide](https://developers.cloudflare.com/tunnel/get-started/) if
these don't match.

1. In the Cloudflare dashboard, go to **Networking > Tunnels** and create a tunnel.
   If you already have one for this app, open it instead.
2. Choose **Docker** as the environment and copy only the token, which is the long
   string after `--token`.
3. Under the tunnel's **Routes**, add a published application. Use the address you
   want, and set the service to `http://homework-tracker:8000`. Don't use
   `localhost` there, because the tunnel runs in its own container.
4. From the project folder, add the token to `.env` and start everything:

   ```bash
   echo "TUNNEL_TOKEN=paste-the-token-here" >> .env
   docker compose up -d --build
   ```

The tunnel should show as **Healthy** in Cloudflare soon after. If you're replacing
an old machine, stop the app there first, so visitors aren't sent to both copies.

### Limit who can reach it

Anyone who finds the address can create an account. To prevent that, add a
Cloudflare Access policy:

1. In Cloudflare's **Zero Trust** dashboard, go to **Access > Applications** and
   add a **Self-hosted** application.
2. Enter the same web address.
3. Add an **Allow** policy listing the email addresses you want to let in.

Visitors then have to pass Cloudflare's check before they see the app's login page.

## Move your existing data

Everything is in one file, `data/homework.db`.

1. On the **old** machine, run this in the project folder:

   ```bash
   docker compose stop
   ```

2. Copy `data/homework.db` to the new machine with a USB drive, `scp` or similar.
   Never add it to GitHub, where anyone could read it.
3. On the **new** machine, run this in the project folder, using the path to your
   copy. It replaces any data already there.

   ```bash
   docker compose stop
   mkdir -p data
   cp /path/to/homework.db data/homework.db
   docker compose up -d --build homework-tracker
   ```

Your usernames and passwords come with the file. You don't need the old `.env`,
but everyone has to sign in again if the key changes. If you use the Cloudflare
tunnel, leave `homework-tracker` off the last command.

## Use the app

- **Add classes** from the dashboard.
- **Add assignments** one at a time from a class's page, or import a file there.
- **Import a spreadsheet** for every class at once under **Settings**. Download the
  CSV template, fill it in with Excel, Google Sheets or Numbers, save it as CSV,
  and upload it. Classes that don't exist yet are created, and assignments you
  already have are skipped.
- **Plan your week** by dragging assignments onto the day you want to do them.
- **Change the look** under **Settings > Appearance**, which has color themes,
  heading fonts and background effects.

A class's page also accepts XML. See `sample_assignments.xml` for the format.

### Sync Canvas and Learning Suite

Go to **Settings**, find **Canvas and Learning Suite**, and click **Connect a
feed**.

| Source | Where to get the link | Covers |
| --- | --- | --- |
| Canvas calendar feed | Canvas > **Calendar** > **Calendar Feed** | All your Canvas courses |
| Learning Suite course feed | Open a course > **Schedule** > **Get iCalendar Feed** | One course, so add one per course |
| Canvas access token (optional) | Canvas > **Account** > **Settings** > **New Access Token** | Adds points and marks submitted work as done; your school may not allow it |

The app checks for changes every 4 hours, or whenever you click **Sync now**. Feed
links and tokens are private and are stored in `data/homework.db`, so treat copies
of that file as private too.

## Update, back up and stop

Run these from the project folder.

**Get the latest version from Settings.** Go to **Settings > App updates** and
click **Update now**. The server backs up your database to `data/backups/` (it keeps
the newest 10), downloads the latest code from GitHub, rebuilds and restarts the
app. If the new version doesn't start, it goes back to the old one by itself. Only
the first account created can see this card; to choose who can, add
`UPDATE_ADMINS=yourusername` (comma-separated) to `.env`.

The button needs a small helper on the server, which you set up once. It runs
outside Docker, so the app itself never gets control of Docker. From the project
folder, run:

```bash
git pull
sudo bash scripts/install-updater.sh
```

It needs systemd, which Debian and the Proxmox container above have. It finishes by
updating and restarting the app once, which takes a few minutes. You can also run
an update by hand at any time with `sudo bash scripts/update.sh`, and read the last
run's output in `data/update/update.log`.

**Get the latest version by hand.** Your data isn't affected.

```bash
git pull
docker compose up -d --build homework-tracker
```

If you use the Cloudflare tunnel, leave `homework-tracker` off the second command.

**Back up your data.** This is safe while the app is running, and puts a dated copy
in your home folder.

```bash
docker compose exec -T homework-tracker python -c "import sqlite3; sqlite3.connect('/data/homework.db').backup(sqlite3.connect('/data/backup.db'))"
cp data/backup.db ~/homework-backup-$(date +%F).db
```

Keep a copy on another device. GitHub doesn't back up your data. On Proxmox, a
scheduled backup of the whole container covers it too.

**Stop the app.** Start it again with the command you used to start it.

```bash
docker compose stop
```

## Troubleshooting

| Problem | What to try |
| --- | --- |
| "Cannot connect to the Docker daemon" | Open Docker Desktop and wait for it to finish starting. |
| The page doesn't load | Run `docker compose ps`, then `docker compose logs homework-tracker` to read the error. |
| "port is already allocated" | Something else is using port 8000. In `docker-compose.yml`, change `127.0.0.1:8000:8000` to `127.0.0.1:8001:8000`, start the app again and open port 8001. |
| It works on that computer but not on others | See [Reach it from other devices at home](#reach-it-from-other-devices-at-home). |
| The `homework-tracker-tunnel` container keeps restarting | Check `TUNNEL_TOKEN` in `.env`. If you don't use the tunnel, run `docker compose stop cloudflared`. |
| The web address doesn't load | Check that the tunnel is **Healthy** in Cloudflare and its service is `http://homework-tracker:8000`. |
| Docker fails inside the Proxmox container | Run the `pct set` command again on the host, then `pct stop` and `pct start`. |

**Forgot a password?** There's no reset email. Change the username and password in
this command and run it from the project folder, then pick a new password under
**Settings** once you're in:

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

## How the project is organized

| Path | What it is |
| --- | --- |
| `backend/` | The API: Python, FastAPI, SQLAlchemy and SQLite |
| `frontend/` | The website: React, Vite and Tailwind CSS |
| `Dockerfile` | Builds the website and packages it with the API |
| `docker-compose.yml` | Runs the app and the optional Cloudflare tunnel |
| `.env.example` | Lists the main settings, without real values |
| `scripts/` | The updater behind **Settings > App updates** |
| `sample_assignments.xml` | Example of the XML import format |
| `data/` | Your database, created when the app first starts and never uploaded |
