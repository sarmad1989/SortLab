# Deploying the Sort Lab server (cheap test setup)

> **Live since 2 Dec 2026:** https://sortlab-501644792458.asia-south1.run.app
> - Cloud Run service `sortlab`, project `english-adventure-515212`, region `asia-south1`
> - Neon project `sortlab` (Singapore), database `sortlab`, role `neondb_owner`, direct host `ep-dawn-star-bidx5dmc.c-5.ap-southeast-1.aws.neon.tech`
> - Secrets: `D:\Android\keys\sortlab-secrets.txt` (never commit)
> - Every push to `main` builds the **repo-root `Dockerfile`** (Cloud Build trigger in the *global* region, inline YAML: `docker build . -f Dockerfile`) and deploys it.

Same stack as English Adventure: **Google Cloud Run** (`asia-south1`) + **Neon PostgreSQL**, auto-deployed from GitHub on every push to `main`.

This "cheap" setup scales to zero when nobody is online, so it costs roughly $0 while testing (Cloud Run free tier, Neon free tier).

## How it stays correct while scaling to zero

- An open SignalR/WebSocket connection counts as an active request, so Cloud Run keeps CPU running while any player has the app open. Match clocks, matchmaking and presence keep working.
- With nobody connected, the instance can shut down. No match can be running then, so nothing is lost.
- Tournament payouts run on startup and whenever someone opens Tournaments (at most once a minute), not only from the background timer.
- First request after an idle spell: about 3–5 s cold start.

## 1. Neon database (2 min)

1. Sign in to Neon (same account as English Adventure). In the existing project, create a **new database** named `sortlab`. Don't reuse `english_adventure`.
2. Copy the **direct** (non-pooler) connection details and write them in Npgsql key=value form. Npgsql does **not** accept the `postgresql://…` URL form:

```
Host=<ep-xxxx>.ap-southeast-1.aws.neon.tech;Database=sortlab;Username=<user>;Password=<password>;SSL Mode=Require
```

## 2. Cloud Run service with auto-deploy (5 min, Cloud Console)

Use the same Google Cloud project as English Adventure.

1. **Cloud Run → Deploy container → Service**, choose **"Continuously deploy from a repository (source or function)"** → **Set up with Cloud Build**.
2. Connect GitHub if asked, then pick repository **`sarmad1989/SortLab`**, branch `^main$`.
3. Build type: **Dockerfile**. Cloud Build always builds from the **repository root** with `-f Dockerfile`, so it uses the root `Dockerfile` (which copies from `server/…`). `server/Dockerfile` is only for `docker compose`.
4. Service name **`sortlab`**, region **`asia-south1`**, **Allow unauthenticated invocations**.
5. Under **Billing**, pick **Request-based**. Under **Service scaling**, set min instances **0** and max instances **1**.
6. Create. The first build takes a few minutes. It will crash until step 3's variables are set; that's expected.

## 3. Settings (Cloud Shell: click the `>_` icon at the top of the Console)

```bash
gcloud config set project <YOUR_PROJECT_ID>   # same project as english-adventure

# Generate secrets once and keep them somewhere safe (e.g. next to the English Adventure secrets file).
JWT=$(openssl rand -base64 48); SEED=$(openssl rand -base64 32); echo "JWT=$JWT"; echo "SEED=$SEED"

gcloud run services update sortlab --region asia-south1 \
  --min-instances=0 --max-instances=1 \
  --cpu=1 --memory=512Mi \
  --concurrency=1000 \
  --timeout=3600 \
  --session-affinity \
  --update-env-vars="^@^ConnectionStrings__SortLab=Host=...;Database=sortlab;Username=...;Password=...;SSL Mode=Require@Jwt__SigningKey=$JWT@Tournaments__SeedSecret=$SEED"
```

Why each flag matters:

| Flag | Reason |
|---|---|
| `--max-instances=1` | Live matches, the queue and presence are in memory. Two instances would split players apart. |
| `--min-instances=0` | Scale to zero, which is the "cheap" part. |
| `--concurrency=1000` | Every open WebSocket counts as one request. The default of 80 would refuse the 81st player. |
| `--timeout=3600` | WebSockets are cut at the timeout (max 60 min). The app reconnects automatically within its 30 s grace. |
| `--session-affinity` | Keeps a phone on the same instance. |
| `^@^…` | Uses `@` as the separator, because the connection string contains `;` and `=`. |

`Database__Provider=Postgres` and `ASPNETCORE_ENVIRONMENT=Production` are already set in the Dockerfile. The database schema is created by EF migrations on first start.

Later, for Google linking, add `Google__ClientIds__0=<web OAuth client id>` the same way.

## 4. Check it

```bash
URL=$(gcloud run services describe sortlab --region asia-south1 --format='value(status.url)'); echo $URL
curl $URL/health          # {"status":"ok","liveMatches":0}
```

Then build the app against it:

```powershell
cd app
flutter run --dart-define=SORTLAB_API=https://sortlab-xxxxxxxx.asia-south1.run.app
```

## Switching to always-on later (when real players arrive)

```bash
gcloud run services update sortlab --region asia-south1 --min-instances=1 --no-cpu-throttling
```

No code changes. This removes cold starts and keeps background timers running. It costs roughly a few tens of dollars a month; check the Cloud Run pricing calculator.

## Troubleshooting

- **Logs:** Cloud Run → `sortlab` → Logs.
- **"The user-provided container failed to start and listen on the port"**: the server crashed at startup. The build logs don't show why; open **Logs Explorer** with `resource.type="cloud_run_revision"` and `resource.labels.service_name="sortlab"`, **no severity filter**, and a time range that covers the deploy.
- **`28P01 password authentication failed for user 'neondb_owner'`**: Value 1 has a wrong or old password. Copy the whole tested line from the secrets file and replace the value completely.
- **"ConnectionStrings:SortLab is required"**: the variable is missing or misspelled (double underscore).
- **"Jwt:SigningKey must be set"**: the `Jwt__SigningKey` variable is missing.
- **Neon timeouts on first request**: Neon also sleeps when idle; the first query after a long pause takes about 1 s. Normal.
