# Homework Tracker — Complete Setup Guide

This guide walks through deploying your homework tracker on Proxmox in a
lightweight LXC container, running it with Docker, and exposing it on your
own subdomain with a Cloudflare Tunnel (no port forwarding required).

Rough time: 30-45 minutes.

---

## 1. What you're deploying

- A single Docker container running a FastAPI backend that also serves the
  built React frontend — one process, one port (8000), one small SQLite
  database file.
- At idle it uses roughly **80-150 MB of RAM** and a small fraction of a
  CPU core. The compose file caps it at 256 MB RAM / 0.5 CPU, which is
  generous headroom for a household of users.
- All data lives in a single folder (`./data`) mounted into the container,
  so backups are just "copy that folder."

---

## 2. Create the Proxmox LXC container

1. In the Proxmox web UI, click **Create CT**.
2. **General:** give it a hostname like `homework-tracker`, set a root
   password or SSH key.
3. **Template:** use **Debian 12** (bookworm) — it's small and Docker
   supports it well.
4. **Resources:**
   - Disk: **8 GB** is plenty (image + database + logs).
   - CPU: **1-2 cores**.
   - Memory: **512 MB** (1 GB if you want extra headroom for `docker build`,
     which briefly uses more memory than running the app does).
   - Swap: 512 MB.
5. **Network:** DHCP or a static IP on your LAN, whichever you normally use.
6. Finish the wizard and **do not start it yet** — one more setting is
   needed first.

### Enable nesting (required for Docker inside an LXC)

Docker needs a few kernel features that are off by default in an
unprivileged LXC. On the Proxmox **host shell**:

```bash
# replace 105 with your container's ID
pct set 105 -features nesting=1,keyctl=1
```

Now start the container (`pct start 105` or from the UI) and open its
console.

> **Alternative:** if you'd rather not enable nesting, you can run this as
> a **privileged** LXC instead, or use a tiny Debian **VM** instead of an
> LXC. Nesting on an unprivileged container is the lightest-weight option
> and is what these instructions assume.

---

## 3. Install Docker in the container

Inside the container's console (or SSH in):

```bash
apt update && apt upgrade -y
apt install -y ca-certificates curl gnupg git

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

apt update
apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

docker run hello-world   # should print a success message
```

If `hello-world` fails with a permissions or cgroup error, double-check
step 2's `pct set ... nesting=1,keyctl=1` was applied and the container was
restarted afterward.

---

## 4. Get the app onto the container

You have the project as a folder/zip from this conversation. Simplest path:
copy it up with `scp` from your own machine, or `git clone` if you push it
to a repo first.

```bash
# from your own computer, not the container:
scp -r homework-tracker root@<container-ip>:/opt/homework-tracker
```

Or, inside the container:

```bash
mkdir -p /opt/homework-tracker
cd /opt/homework-tracker
# unzip the project here if you uploaded a zip
```

---

## 5. Configure and start it

```bash
cd /opt/homework-tracker
cp .env.example .env
```

Generate a real secret key and put it in `.env`:

```bash
echo "SECRET_KEY=$(openssl rand -hex 32)" > .env
```

Build and start:

```bash
docker compose build
docker compose up -d
docker compose logs -f     # Ctrl+C to stop watching, container keeps running
```

Visit `http://<container-ip>:8000` from a browser on your LAN. You should
see the login screen. Click **Create an account** to make the first user —
repeat for each person who'll use it (roommate, sibling, whoever).

> The compose file binds the app to `127.0.0.1:8000` **inside the
> container** by design, so it isn't directly reachable from your LAN yet —
> only the Cloudflare Tunnel (or a reverse proxy, if you set one up
> instead) will expose it. If you want plain LAN access too, edit
> `docker-compose.yml` and remove the `127.0.0.1:` prefix from the `ports:`
> line, then `docker compose up -d` again.

---

## 6. Expose it on a subdomain with Cloudflare Tunnel

This gets you `https://homework.yourdomain.com` (or whatever subdomain you
like) with a valid TLS certificate and zero open ports on your router.
Your domain needs to already be on Cloudflare (free plan is fine).

### 6.1 Create the tunnel (one-time, from the Cloudflare dashboard)

1. Go to the Cloudflare **Zero Trust** dashboard → **Networks → Tunnels**.
2. Click **Create a tunnel**, choose **Cloudflared**, name it (e.g.
   `homework-tracker`).
3. On the "Install and run a connector" step, Cloudflare shows you a
   **token** (a long string). Copy it — you'll use it below instead of
   installing anything manually.
4. Skip past the OS-specific install commands; you'll run cloudflared as a
   container instead.
5. On the **Public Hostname** step, add:
   - **Subdomain:** `homework` (or whatever you want)
   - **Domain:** pick your domain from the dropdown
   - **Service:** `HTTP` → `homework-tracker:8000`

   (`homework-tracker` is the container name from `docker-compose.yml`,
   reachable by that name over the Docker network — no IP needed.)
6. Save.

### 6.2 Run cloudflared as a second container

In `docker-compose.yml`, uncomment the `cloudflared` service at the bottom.
Add the token from step 6.1.3 to your `.env` file:

```bash
echo "TUNNEL_TOKEN=<paste the long token here>" >> .env
```

Then:

```bash
docker compose up -d
```

Cloudflare will show the tunnel as **Healthy** within a few seconds. Visit
`https://homework.yourdomain.com` — it should load the same login screen,
now on your subdomain with HTTPS.

### 6.3 (Strongly recommended) lock the subdomain down

Right now, anyone who discovers your subdomain can hit the **Create an
account** button and register a login. For a tool meant for you and a
small group, add a **Cloudflare Access** policy so only approved people can
reach it at all:

1. Zero Trust dashboard → **Access → Applications → Add an application** →
   **Self-hosted**.
2. Point it at the same subdomain (`homework.yourdomain.com`).
3. Add a policy like "Allow" for a specific list of email addresses (yours
   and your housemates'/family's). Cloudflare will email a one-time login
   code to anyone on the list who visits the site — no password to manage
   on that layer, and it sits in front of the app's own login.

This way there are two layers: Cloudflare Access decides who can even load
the page, and the app's own accounts decide who's logged in as whom.

---

## 7. Using the app

- **Add a class** from the dashboard: number, section, professor, building,
  room, meeting days/times, term, credits, color, and free-form notes.
- **On a class's page**, either:
  - **Import XML** — bulk-load assignments at the start of the semester.
    See `sample_assignments.xml` in the project for the exact format (also
    documented in comments at the top of that file). Fields: name (required),
    due_date (required), type, due_time, preferred_due_date, description,
    points.
  - **Add assignment** — a dialog with the same fields, for anything added
    one at a time as the semester goes on.
- Click any assignment to open its detail page and write a longer
  description/notes.
- **Dashboard** combines every class into one list + calendar, plus a **Due
  this upcoming week** panel with a toggle between the assignment's actual
  due date and your personal preferred date.
- **Weekly Planner** is a drag-and-drop board — grab an assignment and drop
  it on the day you actually want to work on it. The sidebar ("Bring in
  from other weeks") lists everything not currently in the visible week so
  you can pull work earlier; drag something back onto the sidebar to send
  it back to its normal date.
- Click the circle on any assignment to cycle **Not started → In progress →
  Done**; the assignment detail page also has a progress slider (0-100%)
  for partial credit toward "done."
- Colors: each **class** gets its own color (shown as a dot/stripe
  everywhere it appears); each **assignment type** (reading, homework,
  exam, quiz, project, other) has a fixed color/icon so you can tell at a
  glance what kind of work it is, independent of which class it's from.
- **Settings** page: change your password any time. Your display name
  (not username) is what's shown as "logged in as."

---

## 8. Backups

Everything is in one SQLite file:

```bash
cp /opt/homework-tracker/data/homework.db ~/homework-backup-$(date +%F).db
```

Put that in a cron job if you want it automatic:

```bash
# crontab -e, inside the container
0 3 * * * cp /opt/homework-tracker/data/homework.db /opt/backups/homework-$(date +\%F).db
```

Or just include `/opt/homework-tracker/data` in whatever Proxmox backup
job you run for the container (Proxmox's own CT backup/snapshot feature
covers this automatically since it backs up the whole container disk).

---

## 9. Updating the app later

If you make changes to the code (or pull a newer version), from
`/opt/homework-tracker`:

```bash
docker compose build
docker compose up -d
```

Your data isn't touched — it lives in the `./data` volume, separate from
the container image.

---

## 10. Troubleshooting

- **`docker compose up` fails immediately / container restarts in a
  loop:** run `docker compose logs -f` and read the error — most commonly
  a missing `SECRET_KEY` in `.env`, or a build that didn't complete.
- **Can't reach the site over the tunnel but LAN access works:** check
  **Zero Trust → Networks → Tunnels** shows the tunnel as Healthy; confirm
  the Public Hostname's service is `http://homework-tracker:8000` (using
  the container name, not `localhost`, since cloudflared runs in its own
  container).
- **"nesting" errors when starting Docker inside the LXC:** re-run the
  `pct set ... nesting=1,keyctl=1` command from the Proxmox host and fully
  restart the container (`pct stop` then `pct start`, not just a reboot
  from inside it).
- **Forgot a password:** there's no "forgot password" email flow (this is
  a private self-hosted tool with no mail server). To reset one manually,
  exec into the container and use a short Python snippet against the
  SQLite DB:

  ```bash
  docker exec -it homework-tracker python -c "
  from app.database import SessionLocal
  from app.auth import hash_password
  from app import models
  db = SessionLocal()
  u = db.query(models.User).filter(models.User.username == 'theirusername').first()
  u.password_hash = hash_password('a-temporary-password')
  db.commit()
  print('done')
  "
  ```

---

## 11. What's in the project

```
backend/
  requirements.txt
  app/
    main.py          FastAPI app, serves API + built frontend
    database.py       SQLite/SQLAlchemy setup
    models.py         User, ClassModel, Assignment tables
    schemas.py         Pydantic request/response shapes
    auth.py             password hashing + session cookie logic
    routers/
      auth_router.py    register / login / logout / change-password
      classes.py          CRUD for classes
      assignments.py       CRUD for assignments
      import_xml.py         bulk XML import

frontend/
  src/
    pages/            Dashboard, ClassDetail, AssignmentDetail, WeekPlanner,
                       Settings, Login, Register
    components/        Calendar, drag-and-drop day columns, modals, etc.
    context/            Auth + shared data (classes/assignments) state
    lib/                 API client, date helpers, color/type constants

Dockerfile            Multi-stage: builds frontend, bundles with backend
docker-compose.yml     App + optional cloudflared service
sample_assignments.xml  Reference/example for the bulk-import format
```

Enjoy — and good luck this semester.
