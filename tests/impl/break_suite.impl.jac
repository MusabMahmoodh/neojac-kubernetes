impl safeguards -> list[Break] {
    sched = "kubeschedule/impl/schedule.impl.jac";
    jobs = "kubejobs/impl/jobs.impl.jac";
    call = "kubecall/impl/cluster.impl.jac";
    return [
        Break(
            name="a claim names the lease's version",
            package="kubeschedule",
            module="schedule",
            want="a claim keeps the lease's version",
            edits=[
                Edit(
                    path=sched,
                    old="        meta = dict(was);\n",
                    new="        meta = {\"name\": lname, \"annotations\": "
                        "was.get(\"annotations\", {})};\n",
                ),
            ],
        ),
        Break(
            name="a turn still running is not taken",
            package="kubeschedule",
            module="schedule",
            want="a turn still running is not taken",
            edits=[Edit(path=sched, old="and renewed + hold > now {", new="and False {")],
        ),
        Break(
            name="a running turn renews its lease",
            package="kubeschedule",
            module=CLUSTER_PART,
            want="is renewed, so no other pod starts it",
            edits=[
                Edit(
                    path=sched,
                    old="                if not self.renew(s, True) {",
                    new="                if False {",
                ),
            ],
        ),
        Break(
            name="each note is given once",
            package="kubejobs",
            module="jobs",
            want="a log is read for the job's own lines, each once",
            edits=[
                Edit(
                    path=jobs,
                    old="        if count <= already {\n            continue;\n        }\n",
                    new="",
                ),
            ],
        ),
        Break(
            name="a job's input belongs to its job",
            package="kubejobs",
            module="jobs",
            want="the input belongs to its job",
            edits=[
                Edit(
                    path=jobs,
                    old="            \"ownerReferences\": [\n"
                        "                {\"apiVersion\": \"batch/v1\", \"kind\": \"Job\", "
                        "\"name\": id, \"uid\": owner_uid},\n"
                        "            ],\n",
                    new="",
                ),
            ],
        ),
        Break(
            name="the starting pod's token volume is not copied",
            package="kubejobs",
            module="jobs",
            want="a job runs the pod's own program",
            edits=[
                Edit(
                    path=jobs,
                    old="        projected: any = v.get(\"projected\", None);",
                    new="        projected: any = None;",
                ),
            ],
        ),
        Break(
            name="a job runs once",
            package="kubejobs",
            module="jobs",
            want="a job runs the pod's own program",
            edits=[Edit(path=jobs, old="\"backoffLimit\": 0,", new="\"backoffLimit\": 6,")],
        ),
        Break(
            name="the API server's certificate is checked",
            package="kubecall",
            module="cluster",
            want="reached only with a certificate its CA signed",
            edits=[
                Edit(
                    path=call,
                    old="            self.context = "
                        "ssl.create_default_context(cafile=os.path.join(self.account, "
                        "\"ca.crt\"));\n",
                    new="            self.context = "
                        "ssl.create_default_context(cafile=os.path.join(self.account, "
                        "\"ca.crt\"));\n"
                        "            self.context.check_hostname = False;\n"
                        "            self.context.verify_mode = ssl.CERT_NONE;\n",
                ),
            ],
        ),
        Break(
            name="a write is not sent again",
            package="kubecall",
            module="cluster",
            want="a write is never sent twice",
            edits=[
                Edit(
                    path=call,
                    old="again = status == 429 or method == \"GET\";",
                    new="again = True;",
                ),
            ],
        ),
    ];
}

impl broken_copy(w: Work, b: Break, at: int) -> str {
    there = w.copy("break-" + str(at));
    for e in b.edits {
        path = os.path.join(there, e.path);
        with open(path) as f {
            text = f.read();
        }
        if text.count(e.old) != 1 {
            raise RuntimeError(f"{b.name}: {e.path} no longer holds the text to change once");
        }
        write_file(path, text.replace(e.old, e.new));
    }
    return there;
}

impl break_tests(w: Work, checks: Checks, port: int) {
    kube: Kube | None = None;
    try {
        for (at, b) in enumerate(safeguards()) {
            try {
                there = broken_copy(w, b, at);
                if b.module == CLUSTER_PART {
                    if kube is None {
                        kube = Kube(
                            w=w,
                            name=os.environ.get("CLUSTER", "kubetests"),
                            base=os.environ.get("BASE", "ubuntu:24.04"),
                            node_image=os.environ.get("NODE_IMAGE", ""),
                        );
                        kube.make();
                    }
                    k: Kube = kube;
                    deployed(k, w, there, "native");
                    quiet = Checks(quiet=True);
                    held = renewal_holds(k, quiet, "broken");
                    checks.note(not held, f"break {b.name}: caught by '{b.want}'");
                    continue;
                }
                got = run(
                    [w.neojac, "test", b.module + ".jac"], cwd=os.path.join(there, b.package)
                );
                said = got.out + got.err;
                caught = got.code != 0
                    and "FAILED[rt AssertionError]" in said
                    and b.want in said
                    and "did not build" not in said;
                checks.note(
                    caught, f"break {b.name}: caught by '{b.want}'", "" if caught else said[-600:]
                );
            } except Exception as e {
                checks.note(False, f"break {b.name}: ran", type(e).__name__ + ": " + str(e)[:400]);
            }
        }
    } finally {
        if kube is not None {
            done: Kube = kube;
            done.drop();
        }
    }
}
