# The server version (Docker)

The app runs in a Linux container on a server: people open it in the browser (`https://apps.example.ch`), sign in
with the admin password (or with Microsoft), and the nightly run happens on the server - no PC has to stay on. Since
2.80.76 this is the only version; the Windows desktop version is gone. It runs next to NOBS Inventory and uses its
shared HTTPS proxy.

## Set up

On the server that runs NOBS Inventory (Docker Engine with the Compose plugin):

    git clone https://github.com/monsama/intune-app-catalog /opt/intune-app-catalog && cd /opt/intune-app-catalog
    sudo ICA_HOST=apps.example.ch ./deploy.sh

The script

1. writes `.env` (the name, the image, the time zone) and `secrets/admin_password` (generated),
2. pulls `ghcr.io/monsama/intune-app-catalog:<version>` (it builds the image when the pull isn't possible),
3. starts the app and waits until it is healthy,
4. writes the site `proxy/sites/intune-catalog.caddy` into NOBS Inventory's folder (`NOBS_DIR`, default
   `/opt/nobs-inventory`) and restarts `nobs-proxy`,
5. shows the admin password once.

The DNS name must point at the server. The site uses the proxy's default certificate until it has its own -
NOBS Inventory's `sudo ./scripts/install-cert.sh intune-catalog /path/to/apps.pem` installs one.

Without NOBS Inventory's proxy: `sudo ./deploy.sh --no-proxy`, and forward `https://<name>` to
`intune-app-catalog:8080` on the Docker network `nobs-proxy` from the proxy you have.

## First steps

1. Sign in with the admin password.
2. **Settings > Connection**: tenant and client ID, then the certificate:
   - **Import a .pfx...** - the certificate the app registration already has (from an earlier desktop install:
     on that PC, `certmgr.msc` > Personal > the certificate > Export, with the private key), or
   - **Create new certificate...**, then **Entra setup script...**: run it on a Windows PC (right-click > Run with
     PowerShell), sign in there - it adds the certificate and the API permissions to the app registration and
     opens the page for the admin consent. (By hand: **Download .cer**, then in Entra ID Certificates & secrets >
     Upload certificate, and API permissions > Add a permission - Diagnostics > Check permissions lists them.)
3. **Test connection**, Save.
4. **Settings > Storage > Build init.intunewin** - the shared package every Winget app deploys with.
5. Apps already in Intune (from an earlier desktop install, or made in the portal): **Checks > Run checks**, tick
   "In Intune, not in the catalog", **Add to catalog**. Their settings and groups come along. Apps with their own
   installer need it again (Add apps > Installer), so updates can be packaged here.
6. **Settings > Releases > Nightly run > Schedule**: pick the time, **Schedule**. The nightly run (and the fast-track
   check every 2 hours) runs on the server, from its own schedule.

## Sign-in

One admin, one session: signing in ends the session that is open in another browser, which goes back to the
sign-in page and says so. A session also ends after 2 hours without use (`ICA_IDLE_MINUTES`) and 12 hours after
sign-in (`ICA_SESSION_HOURS`). Five wrong passwords within a minute: no password is checked for a minute.

Wrong passwords are counted per client address as the HTTPS proxy reports it (`X-Forwarded-For`), and only
when the request comes from that proxy - `ICA_TRUSTED_PROXY` in `.env`, default `nobs-proxy`. With a proxy of your
own (`--no-proxy`), set it to that proxy's container name or address. Before signing in, a request may carry at most
4 KB and has 3 seconds for it.

### Sign in with Microsoft (Entra ID)

Instead of the shared admin password, people sign in with their own Microsoft account. Entra ID asks for the
password and the second factor, so your MFA and Conditional Access rules apply. The history then says who changed
what, and the sign-out button says who is signed in.

1. **Settings > Connection**: the connection has to work first (the sign-in uses the same app registration and
   proves itself with the same certificate - there is no client secret).
2. **The redirect URI** `https://<ICA_HOST>/auth/callback` on the app registration: the **Entra setup script...**
   adds it (with the certificate and the permissions). By hand: the app registration > Authentication > Add a
   platform > Web > that address.
3. **Settings > Connection > Sign-in**: tick *Sign in with Microsoft*, name the Entra ID group whose members may
   sign in (e.g. `SG-Intune-Catalog-Admins`, or its object ID), *Save sign-in*.
4. Sign out, then **Sign in with Microsoft** - to check that it works.
5. Optional: sign in with the admin password again and untick *The admin password works too*. That is only possible
   once somebody has signed in with Microsoft (step 4), so the new way in is proven before the old one closes.

Which group may sign in, and turning the admin password off, is up to who signs in with the admin password - a
member of the group can't change either. Is the password off: a member turns it on again, then the admin signs in.

Who is in the group is checked with Graph (app-only) at each sign-in, nested groups included - the app's
`Group.Read.All` is enough. Someone outside the group gets a clear "not in the group" on the sign-in page, and the
log says who tried. Still one session at a time: signing in with Microsoft takes over a session that is open.

**The way back in** when Entra ID can't be reached or the setting is wrong while the password is off: set
`ICA_PASSWORD_SIGNIN=1` in `.env`, `docker compose up -d app` - the admin password works again, whatever Settings
says. Remove it afterwards.

How it works: OpenID Connect authorization code with PKCE, `prompt=select_account`, the tenant's own authority (only
its accounts). The code is redeemed by the server with a client assertion signed by the connection's certificate;
the ID token comes straight from Entra ID's token endpoint and is checked (app, tenant, issuer, nonce, times). The
browser gets the session through a one-time code in the address's `#` part (never sent to a server, removed at once,
valid 2 minutes).

To change the password: write the new one (at least 12 characters) into `secrets/admin_password`, then
`docker compose restart app`.

## Scripts for a Windows PC

The server can't look at a PC, so the few things that need one come as a script you run there (right-click > Run
with PowerShell):

- **Entra setup script...** (Settings > Connection): adds the certificate, the API permissions and the redirect URI
  to the app registration; then grant the admin consent.
- **From an app on a PC...** (editor, detection rule): lists the PC's apps; the one you pick is pasted back and
  becomes the rule.
- **Script for a PC's apps...** (Add apps > From a list): runs `winget export` on the PC; its file is chosen there.

Winget search, versions and details come from winget's package index (cdn.winget.microsoft.com), read on the server
and refreshed every 6 hours.

## Operations

| Task | Command |
| --- | --- |
| Update | `sudo ./scripts/update.sh` (git pull, backup, that version's image; goes back when it isn't healthy) |
| Update to a release | `sudo ./scripts/update.sh 2.28.1` |
| Back up | `sudo ./scripts/backup.sh` -> `backup/intune-app-catalog-<time>.tar.gz` (the newest 5 are kept - `ICA_BACKUP_KEEP` - none older than 14 days; built .intunewin packages are left out, the app builds them again) - it holds the certificate's private key: keep it private |
| Logs | `docker compose logs -f app`; the app's own: `docker exec intune-app-catalog ls /app/data/logs` |
| Test a build | `./scripts/docker-smoke.sh` (builds, starts, checks sign-in, takeover, names, winget's index) |

Everything the app keeps is on the volume `intune-app-catalog-data` (`/app/data`): the catalog, packages, settings,
logs, reports and the certificate store. The container itself is read-only and runs without rights.
