# Git Workflow — making commits (and reaching 20 commits)

This repo: `https://github.com/htaremwabit24-dot/hardware-data-warehouse`, branch `main`.
Do all work in this folder (`Dataware house`) in PowerShell or Git Bash.

## The daily loop (one commit = one logical change)

```powershell
git status                                   # what changed? (must be clean before you start)
git diff                                     # review the actual changes before committing
git add <file>                               # stage ONLY this commit's file(s), e.g. git add api/olap.js
git diff --cached                            # review what is about to be committed
git commit -m "feat(olap): add supplierPerformance action"
git push                                     # push main to GitHub (origin/main)
git log --oneline                            # verify history
```

Rules that keep a history presentable:

1. **One logical change per commit.** Don't mix a dashboard tweak, a SQL change and a
   README rewrite in one commit — split with `git add <file>` per commit.
2. **Never commit secrets.** `.env` is git-ignored; only `.env.example` (placeholders) is tracked.
   Check with `git diff --cached` before every commit.
3. **Message format:** `type(scope): short imperative description` — e.g.
   `fix(api): reject non-GET requests in olap handler`. Types: `feat`, `fix`, `docs`, `chore`, `refactor`, `test`.
4. **Push after each commit** (or after a small batch): `git push -u origin main` first time, then `git push`.

## Example: building a history of 20+ commits for this project

Good commits are small slices of real work, in dependency order. For this warehouse:

| # | Example commit | Files |
|---|---|---|
| 1 | `chore(git): expand .gitignore for Vercel and local artifacts` | `.gitignore` |
| 2 | `docs(git): add git workflow guide` | `docs/GIT_WORKFLOW.md` |
| 3 | `docs(vercel): add GitHub to Vercel import guide` | `docs/VERCEL_DEPLOYMENT.md` |
| 4 | `docs(readme): link repo and deployment guides` | `README.md` |
| 5 | `feat(dashboard): add yearly revenue/transactions/category charts` | `index.html` |
| 6 | `feat(health): include service name and checked_at` | `api/health.js` |
| 7 | `fix(db): handle idle pool errors` | `api/_db.js` |
| 8 | `fix(olap): reject non-GET requests with 405` | `api/olap.js` |
| 9–12 | `feat(olap): add <action> action` — `supplierPerformance`, `customerSegments`, `paymentChannelMix`, `monthlyCategory` (one commit each) | `api/olap.js` |
| 13 | `feat(api): add GET /api/version endpoint` | `api/version.js`, `package.json` |
| 14 | `fix(refresh): use timing-safe secret comparison` | `api/refresh.js` |
| 15 | `feat(migrate): log elapsed time per SQL file` | `scripts/migrate.mjs` |
| 16 | `feat(dashboard): SEO/OG meta, API footer links, noscript` | `index.html` |
| 17 | `feat(dashboard): show warehouse date range from /api/health` | `index.html` |
| 18 | `docs(api): document all API endpoints` | `docs/API.md` (+ this table) |
| 19 | `docs(erd): add deployment topology` | `docs/ERD.md` |
| 20 | `chore(release): bump version to 1.3.0` | `package.json`, `README.md` |

To add a commit yourself: make ONE small change above, run the daily loop, repeat.
Twenty small, well-messaged commits beat one giant "final project" commit in any review.

## Undoing mistakes (safe ones)

```powershell
git restore <file>                 # discard unstaged changes to a file
git restore --staged <file>        # unstage, keep the edits
git commit --amend --no-edit       # fold staged fixes into the last commit (before pushing it)
git log --oneline                  # always check where you are first
```

Never `git push --force` to `main` after others have cloned it — prefer a new corrective commit.
