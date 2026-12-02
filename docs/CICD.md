# CI/CD

How a change gets from a commit to the live backend: what runs automatically, what stays manual, and why it is set up this way. Operating the server by hand is in `DEPLOY.md`, and what to do when something alerts is in `docs/RUNBOOK.md`.

Last updated: 22 November 2026.

## The short version

- **CI** runs on **every push to every branch**. It checks formatting, lint and types, and builds the code.
- **CD** runs **only on `main`**, and only after CI passed. It builds the three backend images on GitHub, pushes them to Docker Hub, and, after one approval click, deploys them to the server. If the new release is not healthy, the server goes back to the previous one by itself.
- **The web app** is deployed by Vercel when `main` changes. The pipeline does not touch it.
- **Not automated, on purpose:** database migrations, env files, and changes to the deploy script itself.

```mermaid
flowchart LR
  push["Push to any branch"] --> checks["checks: format, lint, types, build"]
  checks -->|"main only"| images["images: build and push api, ws, workers"]
  images --> approve{"Approve: production"}
  approve --> deploy["deploy: SSH to the server, run deploy.sh"]
  deploy --> health["health check on the server, then on the public addresses"]
  health -->|"fails"| rollback["roll back to the previous release"]
```

## The workflow: `.github/workflows/ci-cd.yml`

**Triggers.** A push to any branch, or the "Run workflow" button. A push that changes only `*.md`, `docs/` or `LICENSE` is skipped, so the badge reflects the last code change. There is no `pull_request` trigger, so code from a fork never runs with the secrets.

**Concurrency.** A newer push to a branch cancels the run that is still going. A run on `main` is never cancelled, because it could be in the middle of a deploy. Deploys run one at a time.

| Job | Runs | What it does |
| --- | --- | --- |
| `checks` | Every branch | Fails if a secret file is committed (any tracked `.env*` except `.env.example`, or a `.pem` key). Installs with `pnpm install --frozen-lockfile`. Runs `format:check`, `lint` and `check-types` for every package, then the build (`prisma generate` and the Next.js build, with placeholder settings). About 1 to 2 minutes. |
| `images` | `main` only, after `checks` | Three jobs at the same time, one each for `api`, `ws` and `workers`. Each runs `docker build -f docker/<name>.Dockerfile .` and pushes `venkateshmaliga/devflow-<name>:<short commit hash>` to Docker Hub. |
| `deploy` | `main` only, after `images` | Waits for approval (environment `production`). Connects over SSH and runs `deploy <hash>` on the server. Then checks the two public `/health` addresses, and rolls back if that check fails. |

**Why the images are built from the Dockerfiles directly.** `docker-compose.yml` lists `env_file: apps/api/.env` and so on. Those files exist only on a laptop, so a build through Compose could fail on GitHub. The Dockerfiles and the build context (`.`) are the same ones Compose uses, so the images are identical.

**Why a commit hash as the label.** Every release has its own tag, so you can always say which commit is running, and a rollback is choosing another tag. `latest` is not used by the pipeline.

**Checks use placeholders.** The build needs the names of the `NEXT_PUBLIC_*` variables and a database address for `prisma generate`. The workflow gives it harmless placeholder values. Nothing connects anywhere, and no real setting is in the repo.

## On the server: `~/devflow/deploy.sh`

A script in `scripts/deploy.sh`, copied to the server with `scp`. It has three actions:

| Action | What it does |
| --- | --- |
| `deploy <hash>` | Saves the images that are running now as the tag `rollback`. Pulls the three images with that hash. Recreates `api`, `ws` and `workers` only (Redis and Caddy are untouched). Waits until `api` and `ws` answer on `127.0.0.1:4000` and `:4001`, and until `workers` stays up with no restart. If all is well, writes `TAG=<hash>` into `~/devflow/.env` and removes older hash tags (the 3 newest are kept). If not, switches back to `rollback` and exits with an error. |
| `rollback` | Switches back to the `rollback` copy and checks health |
| `status` | Shows the tag in `.env`, the containers, and whether `api` and `ws` answer |

It refuses anything else. The hash must be 7 to 40 hexadecimal characters, and nothing after it is accepted. A failed pull changes nothing. It never touches the tags `latest`, `rollback`, or hand-made ones such as `v1`.

I tested it with stand-ins for `docker`, `curl` and `sleep`, in ten situations: a good release, a failed health check, restarting workers, a failed pull, three kinds of hostile input, a manual rollback, a rollback with no copy, and status.

## Security choices

- **A dedicated deploy key.** The pipeline uses its own SSH key, made only for this. The personal key (`devflow.pem`) is never given to GitHub.
- **The key can run one script.** On the server, its line in `~/.ssh/authorized_keys` starts with `restrict,command="/home/ubuntu/devflow/deploy.sh"`. Whatever the caller asks for arrives to the script as a request, and the script validates it. A leaked key cannot open a shell or read files.
- **The server is verified.** The workflow connects with `StrictHostKeyChecking=yes` against the server's own key, stored as a secret. It never accepts an unknown host.
- **A human approves.** The environment `production` has a required reviewer, so nothing reaches the server without a click. This can be removed later to deploy by itself.
- **Secrets are in GitHub, not in the repo.** The checks fail if a secret-looking file is committed.
- **Images contain no secrets.** The env files live only on the server.

## Secrets and settings in GitHub

| Where | Name | Holds |
| --- | --- | --- |
| Actions secrets | `DOCKERHUB_USERNAME` | `venkateshmaliga` |
| Actions secrets | `DOCKERHUB_TOKEN` | A Docker Hub access token with Read and Write |
| Actions secrets | `SSH_HOST`, `SSH_USER` | The server's address and user |
| Actions secrets | `SSH_PRIVATE_KEY` | The private half of the deploy key |
| Actions secrets | `SSH_KNOWN_HOSTS` | The server's own public host key, with its address |
| Environment `production` | Required reviewer | The owner. Self-review is allowed, because there is one person. |

## What stays manual

| Thing | Why | How |
| --- | --- | --- |
| **Database migrations** | New code running against an old schema, or the other way round, breaks the app | Run `prisma migrate deploy` against production **before** merging to `main` (`DEPLOY.md`, section 4.5) |
| **Env files** | They hold secrets and are not in the images | Edit the copy in `prod-env`, `scp` it, then recreate the container (`DEPLOY.md`, section 4.2) |
| **`deploy.sh` itself** | The deploy key cannot overwrite its own script | After changing `scripts/deploy.sh`, `scp` it to `~/devflow/deploy.sh` and run `chmod 700` on it |
| **The web app** | Vercel already deploys it from `main` | Nothing to do |
| **The host metrics script** | Rarely changes | Copy it with `scp` when it does |

## A release, day to day

1. Work on a branch and push it. CI runs.
2. Open a pull request and merge it into `main`. If the change has a migration, run it first.
3. In the Actions tab, wait for `checks` and the three image jobs, then click **Review deployments**, tick `production`, and **Approve and deploy**.
4. The run summary says `Deployed release <hash>`. Check the live site.

## Rollback

- **Automatic.** If the release is not healthy on the server, `deploy.sh` switches back and the run fails. If the public check fails after a good start, the workflow asks the server to roll back.
- **By hand, one step back.** `ssh ... rollback` through the deploy key, or `TAG=rollback docker compose up -d --no-deps api ws workers` on the server.
- **By hand, to a chosen release.** `TAG=<hash> docker compose up -d --no-deps api ws workers`, using any hash tag that is still on the server.
- To go forward again, run the workflow on `main` from the Actions tab.

Never run `docker image prune -a` or `docker system prune -a` on the server. They would delete the `rollback` copy.

## How it was set up (to repeat it)

1. A Docker Hub access token (Read and Write).
2. A key pair for deploying: `ssh-keygen -t ed25519 -f devflow-deploy -C github-actions-deploy -N ""`, kept outside the repo.
3. The script copied to `~/devflow/deploy.sh` and made executable. Tested with `SSH_ORIGINAL_COMMAND=status ./deploy.sh`.
4. The public key added to `~/.ssh/authorized_keys` with the prefix `restrict,command="/home/ubuntu/devflow/deploy.sh"`, after making a backup of the file. Tested three ways from the laptop: the new key runs `status`, the new key is refused anything else, and the personal key still works.
5. The server's host key line: the server's address plus the first two fields of `/etc/ssh/ssh_host_ed25519_key.pub`.
6. The six secrets, and the environment `production` with a required reviewer.

## Problems met while building it

| Symptom | Cause | Fix |
| --- | --- | --- |
| The first run failed at once with `No event triggers defined in on` | The indentation under `on:` was lost when the file was copied from a chat window | Download the file instead of copying it. The key is also quoted (`"on":`), so an editor cannot turn it into `true`. |
| `ws-server#format:check` failed on GitHub | Some files were not formatted with Prettier | Run `pnpm -r run format` before committing |
| `error TS2742: The inferred type of 'router' cannot be named...` in the API, only on GitHub | The shared tsconfig emits declaration files. With pnpm's strict layout, TypeScript cannot name a type from an indirect package, but a laptop's older `node_modules` hides this | `"declaration": false` and `"declarationMap": false` in `apps/api/tsconfig.json`. An app does not publish types. |
| A risk, found before it happened: the build through Compose could not find the env files | `env_file` paths exist only on a laptop | The workflow builds from the Dockerfiles directly |

## Costs and limits

The repository is public, so GitHub Actions minutes are free. The Docker Hub images are public. The pipeline's actions are pinned to major versions (`checkout@v6`, `setup-node@v6`, `pnpm/action-setup@v6`), because GitHub is retiring actions that run on Node 20, so look at them now and then.

## Still open

- [ ] Run the automatic rollback once on the real server (for example with a release that fails its health check on purpose) and the manual `rollback` action, then tick them here.
- [ ] Limit the environment `production` to the branch `main` (Settings, Environments, Deployment branches).
- [ ] Remove the required reviewer when the pipeline has proved itself, to deploy by itself.
- [ ] Tests: the step `pnpm test` is in the workflow as a comment, ready for the Vitest tests.
- [ ] A build cache for the images, to cut the build time.
- [ ] An optional job for production migrations, with a manual approval.
- [ ] SSH port 22 is still open to the internet, with key-only login. The deploy key is restricted, but the personal key can open a shell. Options: `fail2ban`, or AWS Systems Manager.