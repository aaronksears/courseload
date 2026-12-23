# Deployment guide

[Back to the README](../README.md)

- [Run it on a Proxmox server](#run-it-on-a-proxmox-server)
- [Reach it from other devices at home](#reach-it-from-other-devices-at-home)
- [Put it on your own web address](#put-it-on-your-own-web-address)

The app's Docker service is named `homework-tracker`, so you'll see that name in the
commands below.

## Run it on a Proxmox server

On another Debian server, skip to step 2.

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
git clone https://github.com/aaronksears/courseload.git /opt/courseload
cd /opt/courseload
echo "SECRET_KEY=$(openssl rand -hex 32)" > .env
docker compose up -d --build homework-tracker
```

Check that it's running. This should print `200`:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8000
```

To open the app from your own computer, use one of the two sections below.

### 4. Turn on updates from the app

This sets up the **Update now** button and rebuilds the app once:

```bash
bash scripts/install-updater.sh
```

After that, go to **Settings > Server > App updates** to install new versions. By default, only
the first account created can do this.

## Reach it from other devices at home

By default, only the machine running the app can open it. To allow other devices on your
network, create a file named `docker-compose.override.yml` in the project folder:

```yaml
services:
  homework-tracker:
    ports: !override
      - "8000:8000"
```

Run `docker compose up -d homework-tracker`, then open
`http://<that machine's IP address>:8000`. This connection isn't encrypted, so use it
only on a network you trust.

Use the override file instead of editing `docker-compose.yml`, because the updater stops
if files from the repo have been changed.

## Put it on your own web address

A Cloudflare Tunnel gives the app an address such as `https://homework.yourdomain.com`
without opening ports on your router. Your domain must already be on Cloudflare.
Cloudflare sometimes renames its menus, so check
[its tunnel guide](https://developers.cloudflare.com/tunnel/get-started/) if these don't
match.

1. In the Cloudflare dashboard, go to **Networking > Tunnels** and create a tunnel. If
   you already have one for this app, open it instead.
2. Choose **Docker** as the environment and copy only the token, which is the long string
   after `--token`.
3. Under the tunnel's **Routes**, add a published application. Use the address you want,
   and set the service to `http://homework-tracker:8000`. Don't use `localhost` there,
   because the tunnel runs in its own container.
4. From the project folder, add the token to `.env` and start everything:

   ```bash
   echo "TUNNEL_TOKEN=paste-the-token-here" >> .env
   docker compose up -d --build
   ```

The tunnel should show as **Healthy** in Cloudflare soon after. If you're replacing an old
machine, stop the app there first, so visitors aren't sent to both copies.

### Limit who can reach it

Only the first account can be created freely; after that, sign-ups are closed (see
[Add another person](maintenance.md#add-another-person)). The sign-in page itself is still
public. To keep strangers away from that too, add a Cloudflare Access policy:

1. In Cloudflare's **Zero Trust** dashboard, go to **Access > Applications** and add a
   **Self-hosted** application.
2. Enter the same web address.
3. Add an **Allow** policy listing the email addresses you want to let in.

Visitors then have to pass Cloudflare's check before they see the app's login page.

### Let study guide share links through

Share links (`/share/...`) are meant for people without an account, so if you added an
Access policy above, let that one path through. Each link is a long random code that
you can turn off any time, and the page shows only that one study guide.

1. In **Access > Applications**, add another **Self-hosted** application.
2. Use the same address, with the path `share` (so it covers
   `https://homework.yourdomain.com/share/...`). Cloudflare uses the most specific path,
   so this rule wins over the one for the whole site.
3. Give it one policy with the action **Bypass** and the selector **Everyone**.

Cloudflare's [application paths guide](https://developers.cloudflare.com/cloudflare-one/policies/access/app-paths/)
has the details if its menus have moved. Also set `PUBLIC_URL` in `.env` to that same
address, so links you copy while at home use it instead of your home network address:

```bash
echo "PUBLIC_URL=https://homework.yourdomain.com" >> .env
docker compose up -d
```
