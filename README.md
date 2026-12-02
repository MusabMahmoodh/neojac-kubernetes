<p align="center">
  <img src="docs/images/banner.svg" alt="neojac-kubernetes: a neojac app as many pods, with jobs any pod can follow and scheduled functions that run once" width="100%">
</p>

<p align="center">
  <img alt="Kubernetes 1.31" src="https://img.shields.io/badge/Kubernetes-1.31-326ce5">
  <img alt="neojac 0.5.8" src="https://img.shields.io/badge/neojac-0.5.8-2bb3a3">
  <img alt="native and cpython" src="https://img.shields.io/badge/spaces-native%20%7C%20cpython-5a6b7d">
  <a href="https://github.com/MusabMahmoodh/neojac-kubernetes/releases/tag/v0.1.0"><img alt="release" src="https://img.shields.io/badge/release-v0.1.0-326ce5"></a>
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-5a6b7d"></a>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> &middot;
  <a href="#how-it-works">How it works</a> &middot;
  <a href="#the-kubernetes-place">The place</a> &middot;
  <a href="#what-has-been-tested">Tested</a> &middot;
  <a href="docs/operations.md">Operations guide</a>
</p>

Plugins that let an app built with [neojac](https://github.com/jaseci-labs/neojac) run as many pods of one
Deployment. **The app's modules do not change**: you pick the plugins where the app is built, and its
jobs and scheduled functions behave as they do on one machine, across every pod.

> [!NOTE]
> **Status: new.** Use a release by its tag. It has been tested as [below](#what-has-been-tested), on kind,
> not yet on a cloud cluster. [Running an app on Kubernetes](docs/operations.md) says what each pod needs.
>
> This is a community project. It is not part of neojac and is not an official neojac plugin.

| Package | Fills | What it does |
|---|---|---|
| `kubejobs` | `jobs` | Each job runs as a Kubernetes Job, in a pod made like the one that started it |
| `kubeschedule` | `schedule` | Each turn of a scheduled function runs on one pod, held by a Lease |
| `kubecall` | (library) | The Kubernetes API from inside a pod: the service account's token, the cluster's CA, time limits |

## Why neojac-kubernetes

| | |
|---|---|
| 🧩 **No code changes** | `@job` and `@schedule` stay as they are. The plugins are picked where the app is built |
| 👀 **Any pod follows any job** | A job's notes and result are read through the Kubernetes API, so the pod that answers the next request sees them |
| 🛟 **Jobs outlive their pod** | A job is a Kubernetes Job of its own: a rolling update or a crashed pod does not take it down |
| ⏰ **Each turn runs once** | With ten pods, a function scheduled every minute still runs once a minute |
| 🔁 **Turns move when a pod dies** | A Lease holds each turn. When its pod is gone, another takes the next turn |
| 🔐 **Least rights** | A Role of ten verbs in one namespace, the pod's own token, and the cluster's certificate checked |
| 🪶 **Pure Jac** | The Kubernetes API in Jac, over the standard library. No client library, native and cpython spaces |

## Quick start

neojac 0.5.8. A Git package is a whole repository, so the plugins are used from a checkout of a release,
by path: `git clone --branch v0.1.0 https://github.com/MusabMahmoodh/neojac-kubernetes`.

**1. Name them in the app's `jac.toml`, or in a place:**

```toml
[packages]
kubejobs = { path = "../neojac-kubernetes/kubejobs" }
kubeschedule = { path = "../neojac-kubernetes/kubeschedule" }

[jobs]
plugin = "kubejobs"

[schedule]
plugin = "kubeschedule"
```

**2. Give the pods a service account with the rights in [the operations guide](docs/operations.md)**,
and `POD_NAME` from `metadata.name`. `tests/k8s/app.yaml` has all of it.

**3. Build, put the program in an image, deploy.** Nothing else changes.

> [!TIP]
> An app on many pods shares more than its jobs: its graph, accounts, limits and files. [The Kubernetes
> place](#the-kubernetes-place) provides all of it, with Postgres.

## How it works

<p align="center">
  <img src="docs/images/how-it-fits.svg" alt="Pods of one Deployment each hold kubejobs and kubeschedule. They start Jobs and hold Leases through the Kubernetes API, and keep the graph, accounts, limits and files in Postgres" width="100%">
</p>

**A job.** The pod that starts it reads its own spec and makes a Job like itself: the same image,
environment and mounts, running the program once for that job. The input goes in a ConfigMap owned by
the Job, and the notes and result come back in the job pod's log, which any pod can read.

<p align="center">
  <img src="docs/images/turns.svg" alt="With three pods, one runs each turn, held by a Lease. When the pod holding the turns ends, another takes the next turn after the hold runs out" width="100%">
</p>

**A scheduled turn.** Each function has a Lease. A pod that finds a turn due writes the Lease with the
version it read, so of two pods that try at once, one wins. A long turn renews the Lease while it runs.

## The Kubernetes place

`places/kubernetes` provides everything an app shares across pods: the graph, accounts, limits and files
in Postgres (pgstore, `pgauth`, `pglimits`, `pgfiles`, from
[neojac-postgres](https://github.com/MusabMahmoodh/neojac-postgres)), its jobs as Kubernetes Jobs and its
scheduled functions held by Leases. It finds neojac-postgres beside this checkout:

```sh
git clone --branch v0.1.0 https://github.com/MusabMahmoodh/neojac-kubernetes
git clone --branch v0.2.0 https://github.com/MusabMahmoodh/neojac-postgres
neojac build web --place neojac-kubernetes/places/kubernetes
```

The pods need `DATABASE_URL` and the rights in the operations guide. With Postgres alone and no
Kubernetes, neojac-postgres's own `place/` serves several instances anywhere.

<details>
<summary><b>Settings</b>: <code>[jobs.kubejobs]</code> and <code>[schedule.kubeschedule]</code>, or <code>JAC_JOBS_&lt;NAME&gt;</code> and <code>JAC_SCHEDULE_&lt;NAME&gt;</code> where the app runs</summary>

`kubejobs`:

| Setting | Default | What it is |
|---|---|---|
| `prefix` | `jac-job` | The start of each Job's name: 1 to 52 of `a-z`, `0-9` and `-` |
| `container` | the pod's first | The container of the pod whose image, environment and mounts a job's pod takes |
| `keep_seconds` | `3600` | How long a Job, its input and its log stay after it ends (`ttlSecondsAfterFinished`). A job read after that is "no such job" |
| `run_seconds` | `0` | The longest a job may run (`activeDeadlineSeconds`); 0 for no limit |
| `poll_seconds` | `0.5` | The least time between two looks at one job from one pod |
| `largest_input` | `900000` | The most bytes of a job's input, as JSON. It is kept in a ConfigMap, which holds 1 MiB |
| `api_seconds` | `10` | The time limit of one call to the Kubernetes API |

`kubeschedule`:

| Setting | Default | What it is |
|---|---|---|
| `prefix` | `jac-schedule` | The start of each Lease's name. Give each app in a namespace its own |
| `hold_seconds` | `30` | How long a pod holds a turn without renewing it. A pod that ends while it runs a turn holds it this long |
| `tick` | `0.25` | How often a pod looks at what is due |
| `api_seconds` | `5` | The time limit of one call to the Kubernetes API |

</details>

## What it does not do

- A job's notes and result travel in its pod's log, so they must fit in what the cluster keeps of a
  container's log (10 MiB by default). A job whose result was lost that way fails with "its log holds no
  result".
- A pod that follows a job sees each note once; another pod that follows the same job sees them all.
- A turn of a scheduled function is "once a period" by the pods' clocks. Clocks that differ by seconds
  move a turn by that much.
- While the Kubernetes API can't be reached, no pod runs a scheduled function, and each pod says so in
  its log. Jobs can't be started or followed then either.
- It runs only inside a pod. `neojac dev` on a laptop keeps the standard plugins.

## What has been tested

On Linux x86_64, with neojac 0.5.8, on a kind cluster (Kubernetes 1.31.0), with the test app run as 2
pods, native and cpython. The tests are in `tests/`.

| What | Native | cpython |
|---|:-:|:-:|
| A job started on one pod, followed from the other: its result, and each note once | ✅ | ✅ |
| A job that raises fails with its error; an unknown job is "no such job" | ✅ | ✅ |
| A job's input is deleted with its Job | ✅ | ✅ |
| A job goes on when the pod that started it is killed | ✅ | ✅ |
| A scheduled function every 10 s, 2 pods, 60 s: 6 runs, never two in one period | ✅ | ✅ |
| The pod holding the turns is killed: the other pods take them, still once a period | ✅ | ✅ |
| A turn of 9 s with `hold_seconds = 6` is renewed: no other pod starts it | ✅ | ✅ |
| The API server's certificate is checked against the CA; a write is never sent twice (a TLS server of the tests' own) | ✅ | |

**The Kubernetes place**, on kind with 2 pods and Postgres 18.6 outside the cluster: an account made on
one pod with notes written on both, a file made on one pod read on the other, a limit of 3 counted
across both, a job started on one pod followed from the other, a scheduled function once a turn, and all
of it kept after every pod is replaced.

A larger app, its source unchanged, built for the place and run as 2 pods: it answered as one process on
neojac's standard plugins, status and body, signed out, signed in on either pod, and after every pod was
replaced. Its scheduled function was held by one Lease, written again each turn, and taken by a new pod
after the replacement.

Each safeguard is also taken out in turn, to see that the test named for it fails: 9 of 9 were caught.

**Not tested:** a real cluster (EKS, GKE, AKS or any other), more than 2 pods, a cluster whose API server
is down or slow, a node that ends with its pods, many jobs at once, jobs that run for hours, logs past
10 MiB, a Dockerfile-built image (the tests mount the program), and speed and memory.

<details>
<summary><b>How to run the Jac test suites</b></summary>

They need `kind`, `kubectl`, `docker`, `openssl`, and an image with glibc and OpenSSL 3 to run the app in
(`ubuntu:24.04` unless `BASE` names another).

```sh
cd tests
export NEOJAC=/path/to/neojac
WORK=/tmp/kubetests-1 neojac run kubetests -- check cluster breaks
```

| Suite | What it does |
|---|---|
| `check` | Formats, checks, the packages' own tests, and the test app checked for both hosts |
| `cluster` (or `native`, `cpython`) | Makes a kind cluster (`CLUSTER`, `kubetests` unless set), builds the test app for the place in `tests/place`, runs it as 2 pods and tests jobs and scheduled functions, then deletes the cluster |
| `breaks` | Takes out each safeguard in a copy and shows that the test named for it fails |
| `place` | The Kubernetes place on kind, with a Postgres of its own (`PGBIN`, the directory of Postgres's programs) and neojac-postgres (`PGREPO`, its checkout) |

`WORK` must not exist yet. Delete it when you are done.

</details>

## License

[MIT](LICENSE). Parts are adapted from neojac: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
