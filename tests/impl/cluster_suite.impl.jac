impl Kube.env -> dict[str, str] {
    return {"KUBECONFIG": self.w.at("kubeconfig")};
}

impl Kube.kubectl(args: list[str], given: str = "") -> Ran {
    return run(["kubectl"] + args, self.env(), ".", 300.0, given);
}

impl Kube.make {
    share = self.w.at("share");
    os.makedirs(os.path.join(share, "app"), exist_ok=True);
    config = self.w.at("kind.yaml");
    write_file(
        config,
        "kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\nnodes:\n- role: control-plane\n"
            + "  extraMounts:\n  - hostPath: "
            + share
            + "\n    containerPath: /k8splace\n",
    );
    args = [
        "kind",
        "create",
        "cluster",
        "--name",
        self.name,
        "--config",
        config,
        "--kubeconfig",
        self.w.at("kubeconfig"),
        "--wait",
        "180s",
    ];
    if self.node_image != "" {
        args += ["--image", self.node_image];
    }
    must(args);
    tar = self.w.at("base.tar");
    must(["docker", "save", self.base, "-o", tar]);
    must(
        [
            "docker",
            "exec",
            "-i",
            self.name + "-control-plane",
            "ctr",
            "-n",
            "k8s.io",
            "images",
            "import",
            "--platform",
            "linux/amd64",
            "-",
        ],
        stdin_path=tar,
    );
    os.remove(tar);
}

impl Kube.drop {
    run([
        "kind",
        "delete",
        "cluster",
        "--name",
        self.name,
        "--kubeconfig",
        self.w.at("kubeconfig"),
    ]);
}

impl Kube.deploy(command: list[str]) {
    got = self.kubectl(["apply", "-f", os.path.join(self.w.repo, "tests", "k8s", "app.yaml")]);
    if got.code != 0 {
        raise RuntimeError("kubectl apply failed: " + got.err[-500:]);
    }
    patch = [
        {"op": "replace", "path": "/spec/template/spec/containers/0/command", "value": command},
    ];
    self.kubectl(["patch", "deployment", "web", "--type=json", "-p", json.dumps(patch)]);
    self.kubectl(["rollout", "status", "deployment/web", "--timeout=180s"]);
    began = time.time();
    while len(self.pods()) != 2 and time.time() - began < 180.0 {
        time.sleep(1.0);
    }
}

impl Kube.pods -> list[str] {
    got = self.kubectl(["get", "pods", "-l", "app=web", "-o", "json"]);
    if got.code != 0 {
        return [];
    }
    names: list[str] = [];
    for p in json.loads(got.out).get("items", []) {
        meta: dict[str, any] = p.get("metadata", {});
        status: dict[str, any] = p.get("status", {});
        ready = [c for c in status.get("containerStatuses", []) or [] if c.get("ready", False)];
        if "deletionTimestamp" in meta or status.get("phase", "") != "Running" or len(ready) == 0 {
            continue;
        }
        names.append(str(meta["name"]));
    }
    return sorted(names);
}

impl Kube.logged(word: str, since: float) -> list[list[str]] {
    out: list[list[str]] = [];
    for p in self.pods() {
        got = self.kubectl(["logs", p, "--since-time=" + rfc3339(since)]);
        for line in got.out.split("\n") {
            if line.startswith(word + " ") {
                out.append(line.split(" "));
            }
        }
    }
    out.sort(key=lambda (l: list[str]) -> float { return float(l[len(l) - 1]); });
    return out;
}

impl Kube.holder -> str {
    got = self.kubectl([
        "get",
        "lease",
        "-l",
        "app.kubernetes.io/managed-by=kubeschedule",
        "-o",
        "json",
    ]);
    for lease in json.loads(got.out).get("items", []) {
        notes: dict[str, any] = lease.get("metadata", {}).get("annotations", {}) or {};
        if notes.get("kubeschedule.neojac/function", "") == "work.tick" {
            return str(lease.get("spec", {}).get("holderIdentity", ""));
        }
    }
    return "";
}

impl Tunnel.open {
    whole: dict[str, str] = dict(os.environ);
    whole["KUBECONFIG"] = self.k.w.at("kubeconfig");
    self.proc = subprocess.Popen(
        ["kubectl", "port-forward", "pod/" + self.pod, str(self.port) + ":8000"],
        env=whole,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    );
    began = time.time();
    while time.time() - began < 20.0 {
        if self.call("whoami", {}) == self.pod {
            return;
        }
        time.sleep(0.5);
    }
}

impl Tunnel.close {
    if self.proc is not None {
        self.proc.terminate();
        self.proc.wait(10);
        self.proc = None;
    }
}

impl Tunnel.call(function: str, args: dict[str, any]) -> str {
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}/__jac/call/web/api/{function}",
        data=json.dumps({"args": args}).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    );
    try {
        with urllib.request.urlopen(request, timeout=30.0) as got {
            whole: dict[str, any] = json.loads(got.read().decode("utf-8"));
            return str(whole.get("data", ""));
        }
    } except urllib.error.HTTPError as e {
        return "error " + str(e.code);
    } except OSError as e {
        return "no reply " + type(e).__name__;
    }
}

impl Tunnel.ask(method: str, path: str, body: dict[str, any] | None, token: str) -> str {
    heads: dict[str, str] = {"Content-Type": "application/json"};
    if token != "" {
        heads["Authorization"] = "Bearer " + token;
    }
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}{path}",
        data=json.dumps(body).encode("utf-8") if body is not None else None,
        headers=heads,
        method=method,
    );
    try {
        with urllib.request.urlopen(request, timeout=30.0) as got {
            return str(got.status) + " " + got.read().decode("utf-8");
        }
    } except urllib.error.HTTPError as e {
        return str(e.code) + " " + e.read().decode("utf-8", "replace");
    } except OSError as e {
        return "0 " + type(e).__name__;
    }
}

impl Tunnel.follow(id: str) -> list[str] {
    replies: list[str] = [];
    began = time.time();
    while time.time() - began < 120.0 {
        r = self.call("follow", {"id": id});
        replies.append(r);
        if r.startswith("done") or r.startswith("failed") {
            break;
        }
        time.sleep(1.0);
    }
    return replies;
}

impl rfc3339(t: float) -> str {
    return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ");
}

impl runs_overlap(lines: list[list[str]]) -> int {
    spans: list[tuple[float, float, str]] = [];
    for (i, l) in enumerate(lines) {
        if l[1] != "start" {
            continue;
        }
        end = 1.0e18;
        for later in lines[i + 1:] {
            if later[1] == "end" and later[2] == l[2] {
                end = float(later[3]);
                break;
            }
        }
        spans.append((float(l[3]), end, l[2]));
    }
    spans.sort();
    return len([k for k in range(1, len(spans)) if spans[k][0] < spans[k - 1][1]]);
}

impl short_gaps(lines: list[list[str]], least: float) -> int {
    times = sorted([float(l[len(l) - 1]) for l in lines]);
    return len([k for k in range(1, len(times)) if times[k] - times[k - 1] < least]);
}

impl host_binary(w: Work, repo: str, host: str) -> tuple[str, list[str]] {
    project = os.path.join(repo, "tests", "app");
    if host == "cpython" {
        project = w.cpython_app(repo, "app_cpython_" + os.path.basename(repo));
    }
    built = w.build(project, "web", w.place(repo));
    target = os.path.join(w.at("share"), "app", host + "-" + os.path.basename(repo));
    if os.path.exists(target) {
        if os.path.isdir(target) {
            shutil.rmtree(target);
        } else {
            os.remove(target);
        }
    }
    if os.path.isdir(built) {
        shutil.copytree(built, target);
        return (target, ["/opt/app/" + os.path.basename(target) + "/web"]);
    }
    shutil.copy(built, target);
    os.chmod(target, 493);
    return (target, ["/opt/app/" + os.path.basename(target)]);
}

impl deployed(k: Kube, w: Work, repo: str, host: str) {
    (_path, command) = host_binary(w, repo, host);
    k.deploy(command);
}

impl host_tests(k: Kube, w: Work, checks: Checks, host: str, port: int) {
    p = k.pods();
    checks.note(len(p) == 2, f"{host}: two pods run", str(p));
    if len(p) != 2 {
        return;
    }
    t1 = Tunnel(k=k, pod=p[0], port=port);
    t2 = Tunnel(k=k, pod=p[1], port=port + 1);
    t1.open();
    t2.open();
    checks.note(
        t1.call("whoami", {}) == p[0] and t2.call("whoami", {}) == p[1], f"{host}: each pod answers"
    );
    id = t1.call("begin", {"n": 21});
    replies = t2.follow(id);
    joined = "|".join(replies);
    checks.note(
        replies[len(replies) - 1].startswith("done 42 ")
            and joined.count(NOTE_ON) == 1
            and joined.count(NOTE_DONE) == 1,
        f"{host}: a job started on one pod is followed from the other, each note once",
        joined[-300:],
    );
    failed = t1.follow(t2.call("fail", {"n": 5}));
    checks.note(
        failed[len(failed) - 1] == "failed ValueError: boom 5",
        f"{host}: a job that raises fails with its error",
        failed[len(failed) - 1],
    );
    unknown = t1.call("follow", {"id": "jac-job-0000000000"});
    checks.note(unknown == "failed no such job", f"{host}: an unknown job is no such job", unknown);
    had = k.kubectl(["get", "configmap", id, "-o", "name"]).code == 0;
    k.kubectl(["delete", "job", id, "--cascade=background"]);
    gone = False;
    began = time.time();
    while not gone and time.time() - began < 40.0 {
        gone = k.kubectl(["get", "configmap", id, "-o", "name"]).code != 0;
        time.sleep(1.0);
    }
    checks.note(had and gone, f"{host}: a job's input goes with its job");
    id3 = t1.call("begin", {"n": 50});
    t1.close();
    k.kubectl(["delete", "pod", p[0], "--grace-period=0", "--force"]);
    after = t2.follow(id3);
    checks.note(
        after[len(after) - 1].startswith("done 100 "),
        f"{host}: a job outlives the pod that started it",
        after[len(after) - 1],
    );
    t2.close();
    began = time.time();
    while len(k.pods()) != 2 and time.time() - began < 180.0 {
        time.sleep(1.0);
    }
    since = time.time();
    time.sleep(60.0);
    ticks = k.logged("TICK", since);
    who = sorted(set([l[1] for l in ticks]));
    checks.note(
        5 <= len(ticks) <= 7 and short_gaps(ticks, 9.0) == 0,
        f"{host}: with two pods, each turn of a scheduled function runs once",
        f"{len(ticks)} runs in 60 s by {len(who)} pod(s), {short_gaps(ticks, 9.0)} gaps under 9 s",
    );
    holder = k.holder();
    k.kubectl(["delete", "pod", holder, "--grace-period=0", "--force"]);
    since = time.time();
    time.sleep(50.0);
    ticks = k.logged("TICK", since);
    who = sorted(set([l[1] for l in ticks]));
    checks.note(
        len(ticks) >= 3 and short_gaps(ticks, 9.0) == 0 and holder not in who and holder != "",
        f"{host}: when the pod holding a turn dies, another pod takes the turns",
        f"{len(ticks)} runs in 50 s by {who}, holder was {holder}",
    );
    renewal_holds(k, checks, host);
}

impl renewal_holds(k: Kube, checks: Checks, host: str) -> bool {
    k.kubectl(["set", "env", "deployment/web", "JAC_TICKS_OFF=work.tick"]);
    k.kubectl(["rollout", "status", "deployment/web", "--timeout=180s"]);
    began = time.time();
    while len(k.pods()) != 2 and time.time() - began < 180.0 {
        time.sleep(1.0);
    }
    since = time.time();
    time.sleep(45.0);
    lines = k.logged("SLOW", since);
    starts = len([l for l in lines if l[1] == "start"]);
    overlaps = runs_overlap(lines);
    ok = starts >= 2 and overlaps == 0;
    checks.note(
        ok,
        f"{host}: a turn that outlasts its lease's hold is renewed, so no other pod starts it",
        f"{starts} runs in 45 s, {overlaps} overlapping",
    );
    return ok;
}

impl cluster_tests(w: Work, checks: Checks, hosts: list[str], port: int) {
    k = Kube(
        w=w,
        name=os.environ.get("CLUSTER", "kubetests"),
        base=os.environ.get("BASE", "ubuntu:24.04"),
        node_image=os.environ.get("NODE_IMAGE", ""),
    );
    try {
        k.make();
        for (i, host) in enumerate(hosts) {
            try {
                deployed(k, w, w.repo, host);
                host_tests(k, w, checks, host, port + 10 * i);
            } except Exception as e {
                checks.note(
                    False, f"{host}: the cluster tests ran", type(e).__name__ + ": " + str(e)[:500]
                );
            }
        }
    } finally {
        k.drop();
    }
}
