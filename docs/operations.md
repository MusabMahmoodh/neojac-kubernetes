# Running an app on Kubernetes

This page is for whoever runs the app. What the plugins do, and every setting, is in the
[README](../README.md).

## The image

`neojac build` makes a program, not an image. A native program needs glibc, OpenSSL 3 and the system's CA
certificates. A Dockerfile of the kind the tests use (the tests mount the program instead of building
an image, so these lines are **not tested**):

```dockerfile
FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY dist/web-linux-x86_64 /opt/app/web
USER 1000:1000
ENTRYPOINT ["/opt/app/web"]
```

## The service account and its rights

Each pod of the app needs a service account with these rights in its own namespace, and no others
(`tests/k8s/app.yaml` has them):

| API group | Resource | Verbs | For |
|---|---|---|---|
| `batch` | `jobs` | `create`, `get`, `delete` | `kubejobs`: start a job, follow it, take it back if its input could not be made |
| (core) | `configmaps` | `create` | `kubejobs`: a job's input |
| (core) | `pods` | `get`, `list` | `kubejobs`: the pod's own spec, and a job's pod |
| (core) | `pods/log` | `get` | `kubejobs`: a job's notes and result |
| `coordination.k8s.io` | `leases` | `get`, `create`, `update` | `kubeschedule`: whose turn it is |

The token is the one Kubernetes mounts in the pod; it is read again every minute, since it is renewed.
The API server's certificate is checked against the cluster's CA, and its address is the one Kubernetes
gives the pod (`KUBERNETES_SERVICE_HOST`).

**A job's pod has every right the app's pods have,** since it runs as the same service account. It runs
the same program with the same environment, so it reaches what the app reaches.

## What a job's pod is made of

The pod that starts a job reads its own spec, and the job's pod takes from the container it names (or the
first): the image, `imagePullPolicy`, `env`, `envFrom`, `resources`, `securityContext`, `workingDir`
and its mounts; and from the pod: the service account, security context, node selector, tolerations,
affinity, image pull secrets, priority and runtime class, DNS settings and host aliases, and its volumes.
It leaves out ports, probes, other containers and the mounted service account token (Kubernetes mounts
the job's own). Its command is the program's own, with the job's name and its input.

- `POD_NAME` (from `metadata.name`) is best in the environment: without it, the pod's host name is used.
- A Job is run once (`backoffLimit: 0`): a job that fails is not run again, as with `process_jobs`.
- A sidecar the app's pod needs is not copied. Name the app's container with `container` if it is not the
  first.

## Jobs, and when they go

A Job, its input (a ConfigMap owned by the Job) and its pod's log stay `keep_seconds` after it ends, and
then Kubernetes deletes them. Delete one sooner with `kubectl delete job <name>`; its input goes with it.
Their names start with `prefix`, and each carries the label `app.kubernetes.io/managed-by=kubejobs`.

## Scheduled functions

Each scheduled function has one Lease, `<prefix>-<hash of its name>`, labelled
`app.kubernetes.io/managed-by=kubeschedule`. Its annotations say which function it is, when its turn last
began, and whether one runs. A pod that wants a turn writes the Lease with the version it read, so of two
pods that try at once one wins.

- **A turn that runs long** renews its Lease every third of `hold_seconds`, so no other pod starts it.
- **A pod that ends during a turn** holds it until `hold_seconds` pass; then the next turn is taken by
  another pod.
- **Two apps in one namespace** must have different `prefix`es. A Lease that names another function is
  refused, and that pod skips the turn and says why.
- `JAC_TICKS_OFF` still turns a function off on a pod: such a pod never takes its turns.
- To see whose turn it is: `kubectl get lease -l app.kubernetes.io/managed-by=kubeschedule -o yaml`.

## What the messages mean

| Message | What to do |
|---|---|
| `the Kubernetes API is not here` | The program is not in a pod: use the standard plugins where it is not |
| `the pod's service account is not mounted` | Set `automountServiceAccountToken` back to true, for this pod |
| `the Kubernetes API answered 403 Forbidden` | Give the service account the rights above |
| `the Kubernetes API was refused: its certificate` | The API server's certificate is not the cluster CA's: a proxy in the way |
| `kubeschedule skipped a turn` | The API could not be reached, or the Lease names another function. The rest of the line says which |
| `kubeschedule lost its lease while it ran` | The pod could not renew within `hold_seconds`, and another may have started that function |
| `the job failed: DeadlineExceeded` | It ran longer than `run_seconds` |
| `the job's pod ended with OOMKilled` | Give the container more memory |
| `the job ended, and its log holds no result` | Its notes and result were more than the cluster keeps of a log, or the log was lost with its node |
| `no such job` | It ended more than `keep_seconds` ago, or was deleted |
