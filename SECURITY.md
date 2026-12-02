# Security

neojac-kubernetes is a community project, kept by one person. It is not part of neojac.

## Reporting a problem

Please do not put the details of a security problem in a public issue.

- If this repository's **Security** tab has **Report a vulnerability**, use it. Only the maintainers can
  see what you send.
- If it does not, open an issue that asks for a private way to send a report, with no details of the
  problem.

Say which commit you use, with your neojac and Kubernetes versions, and how to show the problem. Never
send a real token, kubeconfig or data.

## Which versions get fixes

Fixes go to `main`, and to a new release. Use the newest release.

## What the plugins rely on

[Running an app on Kubernetes](docs/operations.md) says which rights a pod's service account needs, and
what a job's pod is given.
