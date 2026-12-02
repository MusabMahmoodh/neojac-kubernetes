impl KubeJobs.postinit {
    self.host = None;
    self.cluster = None;
    self.pod = {};
    self.seen = {};
    self.turn = threading.Lock();
}

impl KubeJobs.open(host: dyn JobsHost) {
    if re.fullmatch(PREFIX_FORM, self.prefix) is None {
        raise ValueError(
            "[jobs.kubejobs] prefix: '"
                + self.prefix
                + "' is not 1 to 52 of a-z, 0-9 and '-', starting and ending with a letter or a "
                    "digit",
        );
    }
    if self.keep_seconds < 1 or self.poll_seconds < 0.0 or self.largest_input < 1 {
        raise ValueError(
            "[jobs.kubejobs] keep_seconds and largest_input are at least 1, and poll_seconds at "
            "least 0",
        );
    }
    self.host = host;
}

impl KubeJobs.program -> dyn JobsHost {
    host = self.host;
    if host is None {
        raise RuntimeError("kubejobs was asked before it was opened");
    }
    return host;
}

impl KubeJobs.api -> Cluster {
    with self.turn {
        if self.cluster is None {
            self.cluster = in_cluster(self.api_seconds);
        }
        made: Cluster = self.cluster;
        return made;
    }
}

impl KubeJobs.own_pod -> dict[str, any] {
    if len(self.pod) > 0 {
        return self.pod;
    }
    me = pod_name();
    if me == "" {
        raise RuntimeError(
            "kubejobs can't tell which pod it runs in: neither POD_NAME nor HOSTNAME is set"
        );
    }
    k = self.api();
    k.ready();
    got: dict[str, any] = k.ask(
        "GET", "/api/v1/namespaces/" + k.namespace + "/pods/" + quote(me, safe="")
    );
    self.pod = got;
    return got;
}

impl KubeJobs.start(name: str, input: any) -> str {
    program = self.program();
    data = json.dumps(input);
    size = len(data.encode("utf-8"));
    if size > self.largest_input {
        raise ValueError(
            "a job's input is at most "
                + str(self.largest_input)
                + " bytes with kubejobs, and this one has "
                + str(size),
        );
    }
    pod = self.own_pod();
    k = self.api();
    id = self.prefix + "-" + secrets.token_hex(5);
    command = program.command() + [
        "--job",
        program.owner() or "-",
        name,
        INPUT_DIR + "/" + INPUT_FILE,
        "-",
    ];
    made: dict[str, any] = k.ask(
        "POST",
        "/apis/batch/v1/namespaces/" + k.namespace + "/jobs",
        job_body(pod, id, command, self.container, self.keep_seconds, self.run_seconds),
    );
    uid = str(made["metadata"]["uid"]);
    try {
        k.ask(
            "POST", "/api/v1/namespaces/" + k.namespace + "/configmaps", input_body(id, data, uid)
        );
    } except KubeError as e {
        try {
            k.send(
                "DELETE",
                "/apis/batch/v1/namespaces/" + k.namespace + "/jobs/" + id,
                {"propagationPolicy": "Background"},
            );
        } except KubeError {}
        raise e;
    }
    with self.turn {
        self.seen[id] = Seen();
    }
    return id;
}

impl KubeJobs.read(id: str) -> JobState {
    st = JobState();
    now = time.monotonic();
    with self.turn {
        s = self.seen.get(id, None);
        if s is None {
            s = Seen();
            self.seen[id] = s;
        }
        if s.polled > 0.0 and now - s.polled < self.poll_seconds {
            return st;
        }
        s.polled = now;
        already = s.lines;
    }
    k = self.api();
    k.ready();
    if re.fullmatch("[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?", id) is None {
        st.done = True;
        st.failed = "no such job";
        return st;
    }
    r = k.send("GET", "/apis/batch/v1/namespaces/" + k.namespace + "/jobs/" + id);
    if r.status == 404 {
        with self.turn {
            self.seen.pop(id, None);
        }
        st.done = True;
        st.failed = "no such job";
        return st;
    }
    if r.status != 200 {
        raise KubeError(status=r.status, reason="", said=r.body.decode("utf-8", "replace")[0:300]);
    }
    job: dict[str, any] = json.loads(r.body.decode("utf-8"));
    found: dict[str, any] = k.ask(
        "GET",
        "/api/v1/namespaces/" + k.namespace + "/pods?labelSelector=" + selector({JOB_LABEL: id}),
    );
    pods: list[any] = found.get("items", []) or [];
    how = ended_how(job, pods);
    if len(pods) > 0 {
        phase = str((pods[0].get("status", {}) or {}).get("phase", ""));
        if phase != "Pending" {
            got = k.send(
                "GET",
                "/api/v1/namespaces/"
                    + k.namespace
                    + "/pods/"
                    + str(pods[0]["metadata"]["name"])
                    + "/log?container=job",
            );
            if got.status == 200 {
                total = heard(got.body.decode("utf-8", "replace"), st, already);
                with self.turn {
                    s.lines = total;
                }
            }
        }
    }
    if not st.done and how != "" {
        st.done = True;
        st.failed = "the job ended, and its log holds no result" if how == "complete" else how;
    }
    if st.done {
        with self.turn {
            self.seen.pop(id, None);
        }
    }
    return st;
}

impl KubeJobs.work -> bool {
    if len(sys.argv) != 6 or sys.argv[1] != "--job" or sys.argv[5] != "-" {
        return False;
    }
    owner = sys.argv[2];
    name = sys.argv[3];
    program = self.program();
    def say(kind: str, value: any) {
        sys.stdout.write("\n" + marked(kind, value) + "\n");
        sys.stdout.flush();
    }
    try {
        with open(sys.argv[4]) as f {
            input: any = json.loads(f.read());
        }
        note = lambda (phase: str, text: str) { say("note", [phase, text]); };
        result: any = None;
        if owner == "-" {
            result = program.run(name, input, note);
        } else {
            result = program.run_space(owner, name, input, note);
        }
        say("result", result);
    } except Exception as e {
        say("error", type(e).__name__ + ": " + str(e));
    }
    return True;
}

impl marked(kind: str, value: any) -> str {
    return MARK + json.dumps({kind: value});
}

impl account_volumes(spec: dict[str, any]) -> list[str] {
    out: list[str] = [];
    for v in spec.get("volumes", []) or [] {
        projected: any = v.get("projected", None);
        if projected is None {
            continue;
        }
        for source in projected.get("sources", []) or [] {
            if "serviceAccountToken" in source {
                out.append(str(v["name"]));
                break;
            }
        }
    }
    return out;
}

impl job_body(
    pod: dict[str, any],
    id: str,
    command: list[str],
    container: str,
    keep_seconds: int,
    run_seconds: int,
) -> dict[str, any] {
    spec: dict[str, any] = pod["spec"];
    boxes: list[any] = spec["containers"];
    chosen: any = boxes[0];
    if container != "" {
        named = [b for b in boxes if str(b["name"]) == container];
        if len(named) == 0 {
            raise ValueError(
                "[jobs.kubejobs] container: this pod has no container named '" + container + "'"
            );
        }
        chosen = named[0];
    }
    dropped = account_volumes(spec);
    volumes: list[any] = [
        v
        for v in spec.get("volumes", []) or []
        if str(v["name"]) not in dropped
    ];
    volumes.append({"name": INPUT_VOLUME, "configMap": {"name": id}});
    mounts: list[any] = [
        m
        for m in chosen.get("volumeMounts", []) or []
        if str(m["name"]) not in dropped
    ];
    mounts.append({"name": INPUT_VOLUME, "mountPath": INPUT_DIR, "readOnly": True});
    box: dict[str, any] = {
        "name": "job",
        "image": chosen["image"],
        "command": command,
        "volumeMounts": mounts,
    };
    for key in COPIED_BOX {
        if key in chosen {
            box[key] = chosen[key];
        }
    }
    shape: dict[str, any] = {"restartPolicy": "Never", "containers": [box], "volumes": volumes};
    for key in COPIED_POD {
        if key in spec {
            shape[key] = spec[key];
        }
    }
    labels: dict[str, str] = {MANAGED: "kubejobs", JOB_LABEL: id};
    job_spec: dict[str, any] = {
        "backoffLimit": 0,
        "ttlSecondsAfterFinished": keep_seconds,
        "template": {"metadata": {"labels": labels}, "spec": shape},
    };
    if run_seconds > 0 {
        job_spec["activeDeadlineSeconds"] = run_seconds;
    }
    return {
        "apiVersion": "batch/v1",
        "kind": "Job",
        "metadata": {"name": id, "labels": labels},
        "spec": job_spec,
    };
}

impl input_body(id: str, data: str, owner_uid: str) -> dict[str, any] {
    return {
        "apiVersion": "v1",
        "kind": "ConfigMap",
        "metadata": {
            "name": id,
            "labels": {MANAGED: "kubejobs", JOB_LABEL: id},
            "ownerReferences": [
                {"apiVersion": "batch/v1", "kind": "Job", "name": id, "uid": owner_uid},
            ],
        },
        "data": {INPUT_FILE: data},
    };
}

impl heard(text: str, st: JobState, already: int) -> int {
    count = 0;
    for line in text.split("\n") {
        if not line.startswith(MARK) {
            continue;
        }
        try {
            item: any = json.loads(line[len(MARK):]);
        } except ValueError {
            continue;
        }
        if not isinstance(item, dict) or len(item) != 1 {
            continue;
        }
        count += 1;
        if count <= already {
            continue;
        }
        said: dict[str, any] = item;
        if "note" in said {
            n: list[any] = said["note"];
            st.notes.append((str(n[0]), str(n[1])));
        } elif "result" in said {
            st.done = True;
            st.result = said["result"];
        } elif "error" in said {
            st.done = True;
            st.failed = str(said["error"]);
        }
    }
    return count;
}

impl ended_how(job: dict[str, any], pods: list[any]) -> str {
    status: dict[str, any] = job.get("status", {}) or {};
    for c in status.get("conditions", []) or [] {
        if str(c.get("status", "")) != "True" {
            continue;
        }
        kind = str(c.get("type", ""));
        if kind == "Complete" {
            return "complete";
        }
        if kind == "Failed" {
            why = str(c.get("reason", "")) or "Failed";
            for p in pods {
                for cs in (p.get("status", {}) or {}).get("containerStatuses", []) or [] {
                    ended: any = (cs.get("state", {}) or {}).get("terminated", None);
                    if ended is not None {
                        why += ", the job's pod ended with "
                            + str(ended.get("reason", ""))
                            + " (exit "
                            + str(ended.get("exitCode", ""))
                            + ")";
                    }
                }
            }
            return "the job failed: " + why;
        }
    }
    return "";
}
