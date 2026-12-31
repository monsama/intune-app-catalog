# Security

What the app exposes, what it keeps, and what it never does - for anyone
deciding whether to run it against their tenant.

## The web server

The interface is a page served by the app itself, in its container on your server, behind your HTTPS proxy.

- **A sign-in:** the admin password (read from a Docker secret at start, kept only as a salted PBKDF2 hash), or
  Sign in with Microsoft for the members of one Entra group when you set that up. Five wrong passwords within a
  minute from one address: none from there is checked for a minute.
- **Everyone who can sign in is a full administrator of the app.** A member of the Entra group can do what the admin
  password can - the connection, the sign-in group and turning the password off included - except export the
  certificate's private key. Keep that group small, and let only administrators change its members.
- **One session at a time.** Signing in ends the session that was open (that browser is told it was taken over); a
  session also ends after `ICA_IDLE_MINUTES` without use and `ICA_SESSION_HOURS` after sign-in. Every API call
  carries the session's token, compared in constant time.
- **Only the app's own page can call the API.**
  - Requests addressed to any name other than the server's own (`ICA_HOST`, or `localhost` from inside the
    container for its health check) are refused, which stops DNS rebinding.
  - API calls must be JSON POSTs from the app's own origin. Another web page can't send them: a form can't send
    JSON.
  - Before signing in, only a sign-in fits (4 KB, 3 seconds); a larger body is read only for the open session.
- **Security headers on every response:**
  - a Content Security Policy that allows scripts and styles from the app's own files only, and connections to
    nothing but this server;
  - no framing, no MIME sniffing, no caching, no referrer.
- **Fixed file list:** the page's files are served from a fixed list, so no part of a request is ever joined to a
  folder path.
- **Size limits:** request headers over 64 KB and bodies over 10 MB are not read, and at most 64 requests are
  handled at once.

## Microsoft Graph

- **The app's own sign-in is app-only with a certificate.** There is no
  client secret and no password, and the settings file holds only the
  Tenant ID, Client ID and certificate thumbprint.
- **Certificates** the app creates or imports are kept in the container's
  certificate store, on its data volume. A `.pfx` with the private key is
  exported only for a session signed in with the admin password (not with
  Sign in with Microsoft, unless the server allows it with
  `ICA_ALLOW_PFX_EXPORT=1`), and only with a password of 12 characters or
  more. "Certificates on the server..." deletes one.
- **Your own account is used only by the Entra setup script**, which you
  run on a Windows PC: it uploads the certificate and adds the permissions,
  and you sign in there. The server never sees your account.
- **Every ID the page sends is checked to be a GUID before it goes into a
  Graph address:** app, group, member and script IDs. Group names in
  filters are escaped.

## Logs and messages

- **Upload addresses and tokens:** package uploads go to an Azure Storage
  address with a signature in it. The steps log only the address part,
  without the signature, and never log tokens.
- **A second filter** removes anything shaped like a secret before a line
  reaches the Activity log, the log file or an error on the page:
  - `sig=` signatures;
  - `Bearer` tokens and JSON Web Tokens;
  - `client_secret` / `password` / `access_token` values.

## Running steps

- **Plain commands only.** Background steps start as
  `pwsh -File code/Runner/Invoke-AppStep.ps1 -Spec <file>`, their files on
  the data volume (the app's own folder is read-only in the container).
- **Parameters are values, not code.** They are passed as values and
  splatted, never parsed as PowerShell.
- **On the devices** scripts run as SYSTEM. What a user can write - their own list of installed programs, folders in
  `ProgramData` - is never run or trusted there: a program installed for one user only is removed as that user.
- **Installers for packages** are downloaded over https from public addresses only, each redirect checked, and
  must have the SHA256 winget's manifest gives.
- **Winget:** searches and versions come from winget's own package index
  (read from Microsoft's CDN), queried with the search text as a value.
- **Packages** are built by the app itself - no tool is downloaded.
- **Folder settings** must be inside `/app/data` (the data volume, the only
  place kept across updates and backed up), without quotes, wildcards or
  control characters.

## Releases

The image (`ghcr.io/monsama/intune-app-catalog:<version>`) is built by
GitHub Actions from the tagged commit, smoke-tested (sign-in, refused hosts
and origins, the container's restrictions) and then published; a released
version's image is never replaced. Every action the workflows use is pinned
to an exact commit, not a movable tag, and Dependabot proposes updates as
pull requests. PowerShell in the image is Microsoft's own package of a
version still supported, checked against its SHA256; every build says when
there is a newer one.

## Test mode

`INTUNE_CATALOG_TEST_GRAPH` exists for the automated tests. When it names
a file at start-up, Graph is answered from that file and nothing signs
in. The app makes this obvious:
- the console says **TEST MODE** in red;
- the page shows a TEST MODE badge and banner;
- the settings file is never written.

## Not covered

- **The data you put in:** what the app deploys - install commands,
  detection scripts, platform scripts - runs on your devices as you wrote
  it. Review changes to the catalog as you would review code.

## Reporting a problem

Please report security issues privately to the maintainer through the
contact on <https://monsama.ch>, not in a public issue.
