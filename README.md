# DevFlow

A Linear-style project tracker for small engineering teams, with ideas from Jira. Plan sprints, run a kanban board, track issues with sub-issues, comments and files, and watch your teammates work live.

[**Live demo**](https://dev-flow-blush.vercel.app) · [Status](https://devflow.betteruptime.com) · [Architecture](docs/ARCHITECTURE.md) · [Deployment](DEPLOY.md) · [Monitoring](docs/MONITORING.md) · [CI/CD](docs/CICD.md)

[![CI/CD](https://github.com/venky916/DevFlow/actions/workflows/ci-cd.yml/badge.svg?branch=main)](https://github.com/venky916/DevFlow/actions/workflows/ci-cd.yml)

![DevFlow: two users on one board, with live pointers and a drag marker](docs/images/hero.gif)

**Highlights**
- **Real-time collaboration:** live board, pointers, presence and typing hints, over WebSockets.
- **Background jobs** with retries: notifications, email, activity log and file cleanup.
- **Run like a real service:** uptime checks, logs, error tracking, a public status page, and a CI/CD pipeline that rolls back by itself.
- **Built alone, over seven months,** as one monorepo of 4 apps and 8 packages.

## Why I built it

Jira and Linear are built for large organizations. For a team of about 20 people working on one or a few projects at a time, they can feel heavy: many screens, many settings. DevFlow is a smaller tool for that size. It follows how a small team is organized (a workspace, projects inside it, and a clear hierarchy of roles), keeps navigation simple, and gives good board, list and backlog views, with file attachments.

It is also light to run. The whole backend (API, websocket server, background workers, three Redis instances and the HTTPS proxy) runs on one 2 GB server. The seven containers used about 560 MiB of RAM when idle (measured in November 2026, with a few users).

## Features

**Teams and roles**
- Workspaces with admins and members. Invite people by email.
- Projects inside a workspace, each with its own roles: lead, developer and viewer.

**Planning**
- Sprints: create, start and complete.
- A backlog to plan the sprints, a kanban board with drag and drop, and a list view with filters and sorting.

**Issues**
- Types, priority, labels, due dates and assignees.
- Sub-issues, an issue page and a quick slide-over, and an activity feed.
- "My Issues": everything assigned to you, across projects.

**Comments and files**
- Rich-text comments with @mentions.
- File attachments, stored privately and opened through short-lived signed links.

**Notifications**
- An in-app inbox with an unread count, and email for invites and assigned issues.

**Live collaboration**
- The board updates for everyone as cards move, and you see other people's pointers.
- A card that someone is dragging is marked, so two people do not fight over it.
- Avatars show who has an issue open, and a hint shows who is typing, editing or uploading.

**Everything else**
- Global search with a command palette (Ctrl or Cmd + K), and analytics for workspaces and projects.

## Screenshots

| Board | Issue page |
| --- | --- |
| ![The board, with cards in each column](docs/images/board.png) | ![An issue page with fields, comments, files and activity](docs/images/issue-detail.png) |
| ![The backlog, grouped by sprint](docs/images/backlog.png) | ![Project analytics](docs/images/project-analytics.png) |
| ![Workspace analytics](docs/images/workspace-analytics.png) | |

*Left to right, top to bottom: the board, an issue page, the backlog, project analytics and workspace analytics.*

## Try it

Open the [live demo](https://dev-flow-blush.vercel.app) and sign up with any email. Create a workspace and a project, add an issue, and drag it across the board. To see the live features, open the same project in a second window (a private window works) signed in as a second user.
 
Or sign in with the **demo account**. It is shared, so the data may change and is reset now and then:
 
| Email | Password |
| --- | --- |
| johndoe@gmail.com | Johndoe@123 |
 
The account is named John Doe. It is a member of a prepared workspace, with sprints, issues and comments. One account shows the product. To see two people working at once, open the project in a second window and sign up as a second user with any email.
 
The demo runs on a small AWS server paid for with free credits. If it is down, the [status page](https://devflow.betteruptime.com) shows it, and the GIF and screenshots above show the app running.

## How it works

![DevFlow architecture: the browser, the web app on Vercel, the backend on AWS EC2 (Caddy, api, ws, workers and three Redis), and the services around it, how a release reaches production through GitHub Actions, and how it is watched](docs/images/architecture.png)

- **Web:** a Next.js app on Vercel.
- **API:** Express. It checks who you are and what you may do, applies the rules, and saves to Postgres.
- **Workers:** the slow work (activity log, notifications, email, file deletion) runs in the background, through Redis queues.
- **Live updates:** the API publishes an event to Redis, a websocket server forwards it, and the browser refetches. Pointers and presence go straight through the websocket server.
- **Files:** the browser uploads straight to Cloudflare R2 with a link that the API signs.

More detail, with flow diagrams, is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Engineering decisions

1. **The server decides, the web only hints.** Every permission is checked in the API. The web hides buttons for a better experience, but it is never the protection.
2. **Live updates are hints, and the database is the truth.** A websocket message only tells the browser to refetch. A lost message costs nothing, and the app works if the websocket is down.
3. **Optimistic updates with a rollback.** A dragged card moves on screen at once. If the API refuses, the board goes back to a saved snapshot.
4. **Slow work goes through queues.** The API answers first, and a worker sends the email or writes the activity log afterward. A failed job is retried.
5. **Uploads go straight to storage.** The API only signs a link that names one file key, one type and one size, so large files never pass through it.
6. **User text is escaped before it goes into an email.** An issue title can contain HTML, and it must never become a clickable link in an email sent from the app.
7. **Shared types and schemas.** The web forms, the API and the websocket server use the same Zod schemas, so they cannot disagree about the shape of data.
8. **Safe releases.** Images contain no secrets, every release can be rolled back to the previous image, and production and development use separate databases.

## Production engineering

DevFlow is run like a real service: it is watched, it is deployed by a pipeline, and it can go back to the previous version by itself.

### Monitoring

| Question | Tool | What it does |
| --- | --- | --- |
| Is it up? | **Better Stack** | Checks the API, the websocket server and the web app from outside every 3 minutes. The workers send a heartbeat that stops if they stop. A public status page shows the result. |
| What happened? | **Axiom** | Structured logs from every service, with dashboards for requests, error rate and latency, and one for the server's memory, CPU and disk. A request id follows each request from the API into the workers. |
| What broke? | **Sentry** | Unexpected errors with their stack traces, in all four apps. No personal data is sent, and the volume is capped to stay inside the free plan. |

**A public status page**, with 90 days of history: [devflow.betteruptime.com](https://devflow.betteruptime.com)

![The public status page, with the services shown as operational](docs/images/monitoring-status-page.png)

**Logs and dashboards.** The `DevFlow (prod)` dashboard in Axiom.

| Dashboard, part 1 | Dashboard, part 2 |
| --- | --- |
| ![Axiom production dashboard, part 1](docs/images/monitoring-axiom-prod-1.png) | ![Axiom production dashboard, part 2](docs/images/monitoring-axiom-prod-2.png) |

**One request, followed through the logs.** Every request gets an id. It is copied onto the background jobs that the request starts, so one search shows the API and the workers together.

![One request followed through the logs, from the API into the workers, using its request id](docs/images/monitoring-request-trace.png)

**Errors.** An issue in Sentry, with its stack trace and tags.

| Issue, part 1 | Issue, part 2 |
| --- | --- |
| ![A Sentry issue, part 1](docs/images/monitoring-sentry-1.png) | ![A Sentry issue, part 2](docs/images/monitoring-sentry-2.png) |

More detail, the alert list and the runbook: [docs/MONITORING.md](docs/MONITORING.md) and [docs/RUNBOOK.md](docs/RUNBOOK.md).

### CI/CD

![The GitHub Actions run: checks, three image builds in parallel, then the deploy, all successful](docs/images/cicd-pipeline.png)

- **On every branch:** GitHub Actions checks formatting, lint and types, and builds the code. It fails if a secret file is committed.
- **Only on `main`, after the checks pass:** the three backend images are built at the same time and pushed to Docker Hub, labelled with the commit. The deploy then waits for one approval click.
- **The deploy:** the pipeline connects to the server with a key that can run only one script. The script keeps the running version as a rollback copy, starts the new one, waits until it is healthy, and puts the old one back by itself if it is not.
- **Manual on purpose:** database migrations and env files.

More detail, the secrets and the rollback options: [docs/CICD.md](docs/CICD.md).

## Tech stack

| Layer | What |
| --- | --- |
| Web | Next.js (App Router), React 19, TypeScript, Tailwind CSS v4, Radix UI, TanStack Query and Table, React Hook Form, Zod, Zustand, dnd-kit, Tiptap |
| API | Node 22, Express 5, Prisma 7, Zod |
| Data | PostgreSQL on Neon, Redis (cache, queue, pub/sub), Cloudflare R2 |
| Realtime and jobs | `ws`, Redis pub/sub, BullMQ |
| Services | Firebase Authentication, Gmail (nodemailer) |
| Tooling | pnpm workspaces, Turborepo, ESLint, Prettier, pino |
| Delivery | Docker and Docker Compose, Caddy, Docker Hub, GitHub Actions, Vercel, AWS EC2 |
| Monitoring | Better Stack (uptime, heartbeat, status page), Sentry (errors), Axiom (logs and dashboards) |

It is a monorepo of 4 apps and 8 packages, with 11 database migrations.

## Run it locally

You need Node 22, pnpm 9 and Docker Desktop. The services below all have free plans.

1. **Clone and install:**
   ```bash
   git clone https://github.com/venky916/DevFlow.git
   cd DevFlow
   pnpm install
   ```
2. **Create the services:**
   - **Neon:** a Postgres project. Copy the pooled and the direct connection strings.
   - **Firebase:** a project with Authentication turned on (enable the sign-in methods you want), and a service account key for the backend.
   - **Cloudflare R2:** two buckets (one private, one public) and an API token. Add a CORS rule for `http://localhost:3000`.
   - **Gmail:** an app password for sending email. Without it the app still works, and email jobs fail.
3. **Add the env files.** Copy each `.env.example` to `.env` (in `apps/api`, `apps/ws`, `apps/workers`, `apps/web` and `packages/db`) and fill in the values. The variable names are listed in each example file. The Redis addresses already point at the Docker services.
4. **Create the tables:**
   ```bash
   pnpm --filter @devflow/db run build
   pnpm --filter @devflow/db exec prisma migrate deploy
   ```
5. **Start the backend and the web app:**
   ```bash
   docker compose -f docker-compose.dev.yml up -d
   pnpm --filter web dev
   ```
   Open http://localhost:3000.

Logs: `docker compose -f docker-compose.dev.yml logs -f --tail 20 api ws workers`.

## Quality and tooling

- Strict TypeScript across the repo, and one ESLint and Prettier setup shared by every package.
- Checks: `pnpm -r run lint`, `pnpm -r run check-types` and `pnpm -r run format:check`.
- **CI/CD with GitHub Actions.** Every push to any branch runs the formatting, lint, type and build checks. A push to `main` also builds the three backend images, and, after one approval click, deploys them to the server over a restricted SSH key. The server checks that the new release is healthy and rolls back by itself if it is not. Database migrations stay manual, on purpose. See [docs/CICD.md](docs/CICD.md).
- Structured JSON logs with the service name in every line.
- Each app and package has an `AGENTS.md` that explains its role and rules. Start with the [root one](AGENTS.md).

## Deployment

The web app is built by Vercel on every push to `main`. The backend runs on one AWS EC2 server, in Docker Compose behind Caddy, from images pulled from Docker Hub. Production uses its own Neon database. A push to `main` builds the images on GitHub and deploys them with a health check and an automatic rollback ([CI/CD](docs/CICD.md)). The manual release steps, the rollback and the troubleshooting guide are in [DEPLOY.md](DEPLOY.md).

## What's next

These are plans, not features that exist today.

**Working on it now**
- **AI tagging integration.**

**Planned**
- **An AI worker** that turns git commits into readable text, together with a **GitLab integration**.
- **Links and files inside comments.**
- **Tests:** automated tests (Vitest) for the permission rules and the schemas.
- **Reliability:** idempotency checks, so a job that runs twice has the same result as one that runs once, a dead letter queue for jobs that keep failing, and scheduled background jobs.
- **Customizable board columns.** Today the columns are fixed. Later, each team will add, remove and rename its own.
- **API documentation.**

## Known limitations

- **No automated tests yet.** CI checks formatting, lint, types and the build, and the deploy has a health check, but there are no unit tests.
- **Not every alert has been proven by a drill yet.** I still have to stop a service on purpose to see each alert fire. See [docs/MONITORING.md](docs/MONITORING.md).
- **Pointers, presence and typing hints live in the memory of one websocket server,** so they work for a single instance. Scaling them would need a shared store.
- A member who is removed from a project keeps receiving its live events until their connection drops.
- Dates are stored as timestamps, so a due date can appear a day off for someone in another timezone.
- One server, with no failover.

## How it was built

I used AI tools (Claude) as a pair programmer for code and documentation. I made the product and architecture decisions, tested the app, and deployed it myself.

## About me

I'm M. Venkatesh, a software engineer looking for SDE roles at product-based companies. DevFlow is the project where I practiced designing a full-stack system: permissions, live collaboration, background jobs and a real deployment.

- Portfolio: [portfolio-venkatesh-vert.vercel.app](https://portfolio-venkatesh-vert.vercel.app/)
- Resume: [Resume (PDF)](https://pub-91f60774fdfd4f8db590df7a6eaa0b85.r2.dev/public/Resume.pdf)
- GitHub: [venky916](https://github.com/venky916)
- LinkedIn: [Venkatesh Maliga](https://www.linkedin.com/in/Venkatesh-Maliga)
- Email: venkateshsmsv1999@gmail.com

## License

[MIT](LICENSE)