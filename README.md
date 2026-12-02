# neojac-kubernetes

Plugins that let an app built with [neojac](https://github.com/jaseci-labs/neojac) run as several pods
of one Deployment on Kubernetes, with no change to the app's modules.

| Package | Fills | What it does |
|---|---|---|
| `kubejobs` | `jobs` | Each job runs as a Kubernetes Job, in a pod made like the one that started it. Any pod of the app can follow a job, and a job goes on when the pod that started it ends |
| `kubeschedule` | `schedule` | Each turn of a scheduled function runs on one pod of the app, held by a Lease. When that pod ends, another takes the turns |
| `kubecall` | (library) | The Kubernetes API from inside a pod: the service account's token, the cluster's CA, time limits |

**Status: new, not released.** It has been tested as [below](#what-has-been-tested). How to run an app
with it, and what each pod needs, is in [Running an app on Kubernetes](docs/operations.md).

This is a community project. It is not part of neojac and is not an official neojac plugin.

## Why

neojac's standard `process_jobs` runs a job as a child process of the pod that started it, so only that
pod can follow it, and it ends with that pod. Its standard `loop_schedule` runs every scheduled function
on every pod, so with three pods a function meant to run once a minute runs three times a minute. These
two plugins keep what they need in the Kubernetes API, which every pod reaches.

They share nothing else. The graph, accounts, files and rate limits each have a plugin of their own in
neojac, and the standard ones keep their data in one pod: an app on several pods needs shared plugins
for those too ([pgstore](https://github.com/MusabMahmoodh/neojac-postgres) for the graph).

## Use it

neojac 0.5.8. A Git package is a whole repository with its `jac.toml` at the top, so these packages are
used from a checkout, by path:

```sh
git clone --branch <tag> https://github.com/MusabMahmoodh/neojac-kubernetes
```

In a place ([neojac's docs](https://github.com/jaseci-labs/neojac/blob/main/docs/apps/plugins.md#the-place-a-program-is-built-for)),
or in the app's own `jac.toml`:

```toml
[packages]
kubejobs = { path = "../neojac-kubernetes/kubejobs" }
kubeschedule = { path = "../neojac-kubernetes/kubeschedule" }

[provides]
jobs = "kubejobs"
schedule = "kubeschedule"
```

`tests/place/jac.toml` is a whole place, and `tests/k8s/app.yaml` a Deployment with the service account
and the rights it needs.

## The Kubernetes place

`places/kubernetes` provides everything an app shares across pods: the graph, accounts, limits and files
in Postgres (from [neojac-postgres](https://github.com/MusabMahmoodh/neojac-postgres): pgstore, `pgauth`,
`pglimits`, `pgfiles`), its jobs as Kubernetes Jobs and its scheduled functions held by Leases. It finds
neojac-postgres beside this checkout:

```sh
git clone https://github.com/MusabMahmoodh/neojac-kubernetes
git clone https://github.com/MusabMahmoodh/neojac-postgres
neojac build web --place neojac-kubernetes/places/kubernetes
```

The pods need `DATABASE_URL` and the rights in [Running an app on Kubernetes](docs/operations.md). With
Postgres alone and no Kubernetes, neojac-postgres's own `place/` serves several instances anywhere.

## Settings

`[jobs.kubejobs]`, or `JAC_JOBS_<NAME>` where the app runs:

| Setting | Default | What it is |
|---|---|---|
| `prefix` | `jac-job` | The start of each Job's name: 1 to 52 of `a-z`, `0-9` and `-` |
| `container` | the pod's first | The container of the pod whose image, environment and mounts a job's pod takes |
| `keep_seconds` | `3600` | How long a Job, its input and its log stay after it ends (`ttlSecondsAfterFinished`). A job read after that is "no such job" |
| `run_seconds` | `0` | The longest a job may run (`activeDeadlineSeconds`); 0 for no limit |
| `poll_seconds` | `0.5` | The least time between two looks at one job from one pod |
| `largest_input` | `900000` | The most bytes of a job's input, as JSON. It is kept in a ConfigMap, which holds 1 MiB |
| `api_seconds` | `10` | The time limit of one call to the Kubernetes API |

`[schedule.kubeschedule]`, or `JAC_SCHEDULE_<NAME>`:

| Setting | Default | What it is |
|---|---|---|
| `prefix` | `jac-schedule` | The start of each Lease's name. Give each app in a namespace its own |
| `hold_seconds` | `30` | How long a pod holds a turn without renewing it. A pod that ends while it runs a turn holds it this long |
| `tick` | `0.25` | How often a pod looks at what is due |
| `api_seconds` | `5` | The time limit of one call to the Kubernetes API |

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

On Linux x86_64, with neojac 0.5.8, on a kind cluster (Kubernetes 1.31.0), the test app built for the
place in `tests/place` and run as 2 pods, as a native app and as a cpython app. The tests are in `tests/`.

| What | Native | cpython |
|---|---|---|
| A job started on one pod, followed from the other: its result, and each note once | yes | yes |
| A job that raises fails with its error; an unknown job is "no such job" | yes | yes |
| A job's input is deleted with its Job | yes | yes |
| A job goes on when the pod that started it is killed | yes | yes |
| A scheduled function every 10 s, 2 pods, 60 s: 6 runs, never two in one period | yes | yes |
| The pod holding the turns is killed: the other pods take them, still once a period | yes | yes |
| A turn of 9 s with `hold_seconds = 6` is renewed: no other pod starts it | yes | yes |
| The API server's certificate is checked against the CA; a write is never sent twice (a TLS server of the tests' own) | yes | |

The Kubernetes place, on kind with 2 pods and Postgres 18.6 outside the cluster: an account made on one
pod with notes written on both, a file made on one pod read on the other, a limit of 3 counted across
both, a job started on one pod followed from the other, a scheduled function once a turn, and all of it
kept after every pod is replaced.

Each safeguard is also taken out in turn, to see that the test named for it fails: 9 of 9 were caught.

**Not tested:** a real cluster (EKS, GKE, AKS or any other), more than 2 pods, a cluster whose API server
is down or slow, a node that ends with its pods, many jobs at once, jobs that run for hours, logs past
10 MiB, a Dockerfile-built image (the tests mount the program), and speed and memory.

## Run the tests

The tests are in Jac, in `tests/`. They need `kind`, `kubectl`, `docker`, `openssl`, and an image with glibc and
OpenSSL 3 to run the app in (`ubuntu:24.04` unless `BASE` names another).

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

## License

[MIT](LICENSE). Parts are adapted from neojac: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
