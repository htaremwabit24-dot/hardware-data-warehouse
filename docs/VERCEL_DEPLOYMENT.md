# Deploying to Vercel — step-by-step import guide

Repo: `https://github.com/htaremwabit24-dot/hardware-data-warehouse`

**Architecture reminder (read first):** Vercel hosts only the static dashboard
(`index.html`) and the serverless API (`api/*.js`). Vercel does **not** host the
PostgreSQL database. You need a serverless Postgres (**Neon** recommended — free tier),
load the warehouse into it once, then import the GitHub repo into Vercel.

```
GitHub repo ──(import)──> Vercel project ──> index.html + api/*.js functions
                                                   │  DATABASE_URL (pooled)
Neon Postgres (hardware_dw) <──────────────────────┘
```

## Prerequisites

- A GitHub account (repo already pushed — see `docs/GIT_WORKFLOW.md`).
- A Vercel account — sign up at <https://vercel.com> with "Continue with GitHub"
  so Vercel can read your repo. Authorise access to `hardware-data-warehouse`
  (or to all repos) when prompted.
- A Neon account — <https://neon.tech> (free tier is enough).
- Node.js 18+ on your machine **only** for the one-off database load in Step 2.
  (Vercel supplies Node at deploy time; `package.json` declares `engines.node >= 18`.)

## Step 1 — Create the Neon database

1. Neon console → **New Project**. Name: `hardware_dw`. Pick a region close to
   your users; keep the default Postgres version.
2. Open the project dashboard and copy **both** connection strings:
   - the **pooled** one (host contains `-pooler`) → used by the Vercel app as `DATABASE_URL`;
   - the **direct / unpooled** one (no `-pooler`) → used locally for the migration as `DIRECT_URL`.
   Both end with `?sslmode=require`. **Never commit these strings** — they are passwords.

## Step 2 — Load the warehouse once (from your machine)

In this project folder, in PowerShell (adjust the URL — use the *direct* string):

```powershell
npm install
$env:DIRECT_URL = "postgres://USER:PASSWORD@ep-xxxx.region.aws.neon.tech/hardware_dw?sslmode=require"
$env:ALLOW_DB_RESET = "true"        # only for this first build: it drops/recreates schemas
npm run migrate
```

This runs `sql/01…07, 10, 11, 09` via `scripts/migrate.mjs` (each file in its own
transaction): schemas, 10 years of seed data (2016–2025), ETL load, views/OLAP
materialized view, data marts, metadata and DQ checks. Expect a few minutes.
After it finishes, remove `ALLOW_DB_RESET` — never leave it set on a populated DB
(the runner also refuses to rebuild a populated DB without it).

Quick sanity check in the Neon SQL editor:

```sql
SELECT * FROM dw.vw_branch_performance_summary ORDER BY revenue_rank;
-- expect 6 branches: BR001 Mbarara … BR006 Isingiro
```

## Step 3 — Import the repo into Vercel

1. Go to <https://vercel.com/new> (or Vercel dashboard → **Add New… → Project**).
2. Under **Import Git Repository**, find `htaremwabit24-dot/hardware-data-warehouse`
   → **Import**. (If it is not listed, click the GitHub account selector and grant
   Vercel access to that repo, then refresh.)
3. Configure the project:
   - **Project Name:** `hardware-data-warehouse` (or accept the default).
   - **Framework Preset:** `Other` — this repo is zero-build: static `index.html`
     plus `api/*.js` functions are auto-detected; nothing compiles at deploy time.
   - **Root Directory:** `./` (this folder). **Build Command:** leave empty / default.
     **Output Directory:** leave empty / default. Do not add a build command.
4. Click **Deploy**. The first deploy will come up with an error banner on the
   dashboard ("DATABASE_URL is not configured…") — that is expected until Step 4.
   Do not panic; the site skeleton loads, the API fails closed until env vars exist.

## Step 4 — Set environment variables, then redeploy

Vercel → your project → **Settings → Environment Variables**. Add for
**Production** (and Preview if you use preview deploys):

| Variable | Value | Where from |
|---|---|---|
| `DATABASE_URL` | Neon **pooled** (`-pooler…`) string | Step 1 |
| `REFRESH_SECRET` | a long random string you invent (e.g. 32+ chars) | protects `POST /api/refresh` |

Do **not** set `DIRECT_URL` or `ALLOW_DB_RESET` in Vercel — those are for the
local migration only. `.env.example` lists all five variables with explanations.

Then **Deployments → ⋯ → Redeploy** (or push any commit — every push to `main`
auto-deploys). Env-var changes only apply to *new* deployments, hence the redeploy.

## Step 5 — Verify

1. Open your deployment URL (e.g. `hardware-data-warehouse.vercel.app`).
   Dashboard KPI cards should show: Branches `6`, ~90,201 sales lines, revenue, stock problems.
2. Visit `<your-url>/api/health` — expect:

   ```json
   {"ok":true,"service":"hardware-data-warehouse","branches":6,"sales_lines":90201,"purchase_lines":6000,"inventory_snapshots":34560,"first_date":"2016-01-01","last_date":"2025-12-31","checked_at":"..."}
   ```

3. `<your-url>/api/version` → `{"ok":true,"name":"hardware-data-warehouse","version":"1.7.0",…}`
4. `<your-url>/api/olap?action=branchSummary` → 6 rows ordered by `revenue_rank`.
   Other actions: `yearlyTrend`, `category`, `topProducts`, `rollup`, `monthlyBranch&year=2025&branch=BR001`,
   `supplierPerformance`, `customerSegments`, `paymentChannelMix`, `monthlyCategory`,
   `branchTopProducts&branch=BR001`, `branchLeastProducts&branch=BR001`, `branchCategoryShare&branch=BR001`,
   `branchProducts&branch=BR001`, `branchDailyTrend&branch=BR001&year=2025`,
   `inventoryProblems`, `metadata`. See `docs/API.md`.
5. Refresh test (optional, proves `REFRESH_SECRET` works):
   `POST /api/refresh` with header `x-refresh-secret: <your secret>` → `{"ok":true,…}`.
   Without the header it must return `401`.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Dashboard loads, red banner "DATABASE_URL is not configured" | Step 4 skipped, or added vars after deploy without redeploying. Add vars → Redeploy. |
| `/api/health` → 502 "Database unreachable" | Wrong host/credentials, or SSL: Neon URLs must keep `?sslmode=require`. Re-copy from Neon. |
| `/api/olap?action=monthlyBranch` errors, others fine | OLAP materialized view missing → Step 2 (migrate) was not run to completion. |
| Deploy fails / framework detected as something odd | Framework Preset must be **Other**, no build command (zero-build repo). |
| Repo not visible in Vercel import list | Grant Vercel GitHub access to `htaremwabit24-dot/hardware-data-warehouse` (GitHub → Settings → Applications → Vercel), then retry. |
| `npm run migrate` refuses to run | DB already populated and `ALLOW_DB_RESET` unset — intended guard. Set it only for a deliberate rebuild. |
| Node not found locally for Step 2 | Install Node 18+ from <https://nodejs.org>, reopen the terminal, re-run. Vercel deploys do not need local Node. |

## Ongoing updates

- Push to `main` on GitHub → Vercel auto-builds a new production deployment.
- `vercel.json` raises function timeout to 60s (`api/*.js`); no other config needed.
- To refresh OLAP/marts after new data lands: run
  `CALL etl.refresh_olap_mv(); CALL etl.refresh_data_marts();` in the Neon SQL
  editor, or `POST /api/refresh` with `x-refresh-secret` (Vercel Cron can call it
  on a schedule; the endpoint stays disabled until `REFRESH_SECRET` is set).
