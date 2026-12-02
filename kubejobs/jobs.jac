import json;
import re;
import secrets;
import sys;
import threading;
import time;
import from urllib.parse { quote }
import from jobs.contract { JobState, Jobs, JobsHost }
import from kubecall.cluster { Cluster, in_cluster, pod_name, selector }
import from kubecall.errors { KubeError }

glob MARK: str = "\x1ekubejobs ",
     INPUT_DIR: str = "/var/run/kubejobs",
     INPUT_FILE: str = "input.json",
     INPUT_VOLUME: str = "kubejobs-input",
     MANAGED: str = "app.kubernetes.io/managed-by",
     JOB_LABEL: str = "kubejobs.neojac/job",
     PREFIX_FORM: str = "[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?",
     COPIED_BOX: list[str] = [
         "imagePullPolicy",
         "env",
         "envFrom",
         "resources",
         "securityContext",
         "workingDir",
     ],
     COPIED_POD: list[str] = [
         "serviceAccountName",
         "automountServiceAccountToken",
         "securityContext",
         "nodeSelector",
         "tolerations",
         "affinity",
         "imagePullSecrets",
         "priorityClassName",
         "runtimeClassName",
         "enableServiceLinks",
         "dnsPolicy",
         "dnsConfig",
         "hostAliases",
     ];

obj Seen {
    has lines: int = 0,
        polled: float = 0.0;
}

obj KubeJobs(Jobs) {
    has prefix: str = "jac-job",
        container: str = "",
        keep_seconds: int = 3600,
        run_seconds: int = 0,
        poll_seconds: float = 0.5,
        largest_input: int = 900000,
        api_seconds: float = 10.0;

    has host: dyn JobsHost | None postinit,
        cluster: Cluster | None postinit,
        pod: dict[str, any] postinit,
        seen: dict[str, Seen] postinit,
        turn: any postinit;

    def postinit;
    def open(host: dyn JobsHost);
    def program -> dyn JobsHost;
    def api -> Cluster;
    def own_pod -> dict[str, any];
    def start(name: str, input: any) -> str;
    def read(id: str) -> JobState;
    def work -> bool;
}

def marked(kind: str, value: any) -> str;
def account_volumes(spec: dict[str, any]) -> list[str];
def job_body(
    pod: dict[str, any],
    id: str,
    command: list[str],
    container: str,
    keep_seconds: int,
    run_seconds: int,
) -> dict[str, any];
def input_body(id: str, data: str, owner_uid: str) -> dict[str, any];
def heard(text: str, st: JobState, already: int) -> int;
def ended_how(job: dict[str, any], pods: list[any]) -> str;
