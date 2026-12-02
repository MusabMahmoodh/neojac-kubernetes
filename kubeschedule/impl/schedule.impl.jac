impl KubeSchedule.postinit {
    self.cluster = None;
    self.me = "";
}

impl KubeSchedule.open(host: dyn Host) {
    if re.fullmatch(PREFIX_FORM, self.prefix) is None {
        raise ValueError(
            "[schedule.kubeschedule] prefix: '"
                + self.prefix
                + "' is not 1 to 42 of a-z, 0-9 and '-', starting and ending with a letter or a "
                    "digit",
        );
    }
    if self.hold_seconds < 3 or self.tick <= 0.0 {
        raise ValueError(
            "[schedule.kubeschedule] hold_seconds is at least 3, and tick more than 0"
        );
    }
}

impl KubeSchedule.api -> Cluster {
    if self.cluster is None {
        self.cluster = in_cluster(self.api_seconds);
    }
    made: Cluster = self.cluster;
    made.ready();
    return made;
}

impl KubeSchedule.lease_path(name: str) -> str {
    k = self.api();
    return "/apis/coordination.k8s.io/v1/namespaces/"
        + k.namespace
        + "/leases/"
        + lease_name(self.prefix, name);
}

impl KubeSchedule.start(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]) {
    self.me = pod_name();
    if self.me == "" {
        raise RuntimeError(
            "kubeschedule can't tell which pod it runs in: neither POD_NAME nor HOSTNAME is set"
        );
    }
    self.api();
    threading.Thread(target=lambda { self.keep_time(work, on_loop) }, daemon=True).start();
}

impl KubeSchedule.claim(s: Scheduled, now: float) -> tuple[bool, float] {
    k = self.api();
    path = self.lease_path(s.name);
    lname = lease_name(self.prefix, s.name);
    r = k.send("GET", path);
    if r.status == 404 {
        made = k.send(
            "POST",
            "/apis/coordination.k8s.io/v1/namespaces/" + k.namespace + "/leases",
            claimed(None, lname, s.name, self.me, now, self.hold_seconds),
        );
        if made.status == 201 {
            return (True, now + s.every);
        }
        if made.status == 409 {
            return (False, now + self.tick);
        }
        raise failure(made.status, made.body);
    }
    if r.status != 200 {
        raise failure(r.status, r.body);
    }
    lease: dict[str, any] = json.loads(r.body.decode("utf-8"));
    (may, next_at) = may_claim(lease, s.name, s.every, now);
    if not may {
        return (False, next_at);
    }
    put = k.send("PUT", path, claimed(lease, lname, s.name, self.me, now, self.hold_seconds));
    if put.status == 200 {
        return (True, now + s.every);
    }
    if put.status == 409 {
        return (False, now + self.tick);
    }
    raise failure(put.status, put.body);
}

impl KubeSchedule.renew(s: Scheduled, running: bool) -> bool {
    k = self.api();
    path = self.lease_path(s.name);
    for _ in range(3) {
        r = k.send("GET", path);
        if r.status != 200 {
            return False;
        }
        lease: dict[str, any] = json.loads(r.body.decode("utf-8"));
        spec: dict[str, any] = lease.get("spec", {}) or {};
        if str(spec.get("holderIdentity", "")) != self.me {
            return False;
        }
        spec["renewTime"] = stamp(time.time());
        lease["spec"] = spec;
        meta: dict[str, any] = lease.get("metadata", {}) or {};
        notes: dict[str, any] = meta.get("annotations", {}) or {};
        notes[RUNNING] = "1" if running else "0";
        meta["annotations"] = notes;
        lease["metadata"] = meta;
        put = k.send("PUT", path, lease);
        if put.status == 200 {
            return True;
        }
        if put.status != 409 {
            return False;
        }
    }
    return False;
}

impl KubeSchedule.keep(s: Scheduled, stop: list[bool]) {
    every = max(1.0, float(self.hold_seconds) / 3.0);
    waited = 0.0;
    while not stop[0] {
        time.sleep(0.1);
        waited += 0.1;
        if waited >= every and not stop[0] {
            waited = 0.0;
            try {
                if not self.renew(s, True) {
                    print(s.name + ": kubeschedule lost its lease while it ran");
                    return;
                }
            } except KubeError as e {
                print(s.name + ": kubeschedule could not renew its lease: " + str(e));
            }
        }
    }
}

impl KubeSchedule.turn_of(s: Scheduled, waiting: list[bool], at: int) -> Callable[[], None] {
    return lambda {
        stop = [False];
        keeper = threading.Thread(target=lambda { self.keep(s, stop) }, daemon=True);
        keeper.start();
        try {
            run_once(s);
        } finally {
            stop[0] = True;
            keeper.join();
            try {
                self.renew(s, False);
            } except KubeError as e {
                print(s.name + ": kubeschedule could not release its lease: " + str(e));
            }
            waiting[at] = False;
        }
    };
}

impl KubeSchedule.keep_time(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]) {
    due: list[float] = [time.time() for _ in work];
    waiting: list[bool] = [False for _ in work];
    said: list[str] = ["" for _ in work];
    forever {
        for k in range(len(work)) {
            now = time.time();
            if due[k] > now or waiting[k] {
                continue;
            }
            try {
                (mine, next_at) = self.claim(work[k], now);
                said[k] = "";
            } except (KubeError, ValueError) as e {
                if str(e) != said[k] {
                    print(work[k].name + ": kubeschedule skipped a turn: " + str(e));
                    said[k] = str(e);
                }
                due[k] = now + min(work[k].every, 5.0);
                continue;
            }
            due[k] = next_at;
            if mine {
                waiting[k] = True;
                on_loop(self.turn_of(work[k], waiting, k));
            }
        }
        time.sleep(self.tick);
    }
}

impl lease_name(prefix: str, name: str) -> str {
    return prefix + "-" + hashlib.sha256(name.encode("utf-8")).hexdigest()[0:20];
}

impl may_claim(lease: dict[str, any], name: str, every: float, now: float) -> tuple[bool, float] {
    meta: dict[str, any] = lease.get("metadata", {}) or {};
    notes: dict[str, any] = meta.get("annotations", {}) or {};
    spec: dict[str, any] = lease.get("spec", {}) or {};
    said = str(notes.get(FUNCTION, name));
    if said != name {
        raise ValueError(
            "the lease " + str(meta.get("name", "")) + " is held for another function, " + said
        );
    }
    ran = float(str(notes.get(RAN, "0")) or "0");
    renewed = seconds_of(str(spec.get("renewTime", "") or ""));
    hold = float(spec.get("leaseDurationSeconds", 0) or 0);
    due = ran + every;
    if str(notes.get(RUNNING, "0")) == "1" and renewed + hold > now {
        return (False, max(due, renewed + hold));
    }
    if due > now {
        return (False, due);
    }
    return (True, now + every);
}

impl claimed(
    lease: dict[str, any] | None, lname: str, name: str, me: str, now: float, hold: int
) -> dict[str, any] {
    meta: dict[str, any] = {"name": lname};
    if lease is not None {
        was: dict[str, any] = lease.get("metadata", {}) or {};
        meta = dict(was);
    }
    notes: dict[str, any] = dict(meta.get("annotations", {}) or {});
    notes[FUNCTION] = name;
    notes[RAN] = f"{now:.6f}";
    notes[RUNNING] = "1";
    meta["annotations"] = notes;
    labels: dict[str, any] = dict(meta.get("labels", {}) or {});
    labels[MANAGED] = "kubeschedule";
    meta["labels"] = labels;
    return {
        "apiVersion": "coordination.k8s.io/v1",
        "kind": "Lease",
        "metadata": meta,
        "spec": {
            "holderIdentity": me,
            "leaseDurationSeconds": hold,
            "acquireTime": stamp(now),
            "renewTime": stamp(now),
        },
    };
}

impl run_once(s: Scheduled) {
    try {
        s.run();
    } except Exception as e {
        print(s.name + " failed: " + str(e));
    }
}
