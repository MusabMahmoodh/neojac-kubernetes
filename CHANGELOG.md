# Changelog

## 0.1.0

- `kubejobs`, a `jobs` plugin: each job runs as a Kubernetes Job, in a pod made like the one that started
  it, and any pod can follow it through the Kubernetes API.
- `kubeschedule`, a `schedule` plugin: each turn of a scheduled function runs on one pod, held by a Lease
  and renewed while it runs.
- `kubecall`, a library: the Kubernetes API from inside a pod, with the service account's token, the
  cluster's CA checked and a limit on every call.
- `places/kubernetes`, a place that adds the graph, accounts, limits and files in Postgres from
  neojac-postgres 0.2.0.
- Tests in Jac on kind, native and cpython, and a check that removing each safeguard makes a test fail.
