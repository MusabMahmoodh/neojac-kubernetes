impl HostPg.postinit {
    self.password = secrets.token_hex(16);
    self.data = self.w.at(f"pg{self.port}");
}

impl HostPg.tool(name: str) -> str {
    return os.path.join(self.pgbin, name);
}

impl HostPg.make {
    write_file(self.w.at("pg_owner"), self.password);
    must([
        self.tool("initdb"),
        "-D",
        self.data,
        "-U",
        "super",
        "--pwfile=" + self.w.at("pg_owner"),
        "-A",
        "scram-sha-256",
        "-E",
        "UTF8",
        "--locale=C",
    ]);
    subnet = ".".join(self.listen.split(".")[0:2]) + ".0.0/16";
    with open(os.path.join(self.data, "postgresql.conf"), "a") as f {
        f.write(
            f"listen_addresses = '127.0.0.1,{self.listen}'\nport = {self.port}\n"
                + f"unix_socket_directories = '{self.data}'\n",
        );
    }
    write_file(
        os.path.join(self.data, "pg_hba.conf"),
        "local all all scram-sha-256\nhost all all 127.0.0.1/32 scram-sha-256\n"
            + f"host all all {subnet} scram-sha-256\n",
    );
    must([self.tool("pg_ctl"), "-D", self.data, "-l", self.w.at("pg.log"), "-w", "start"]);
    for sql in [
        f"create role app login password '{self.password}'",
        "create database app owner app",
    ] {
        must(
            [
                self.tool("psql"),
                "-qAtX",
                "-h",
                "127.0.0.1",
                "-p",
                str(self.port),
                "-U",
                "super",
                "-d",
                "postgres",
                "-c",
                sql,
            ],
            env={"PGPASSWORD": self.password},
        );
    }
}

impl HostPg.stop {
    if os.path.exists(os.path.join(self.data, "postmaster.pid")) {
        run([self.tool("pg_ctl"), "-D", self.data, "-m", "fast", "-w", "stop"]);
    }
}

impl HostPg.url -> str {
    return f"postgresql://app:{self.password}@{self.listen}:{self.port}/app";
}

impl gateway(k: Kube) -> str {
    got = run([
        "docker",
        "network",
        "inspect",
        "kind",
        "-f",
        "{{range .IPAM.Config}}{{.Gateway}} {{end}}",
    ]);
    for g in got.out.split() {
        if "." in g {
            return g;
        }
    }
    raise RuntimeError("kind's network has no IPv4 gateway: " + got.out + got.err);
}

impl data_of(reply: str) -> any {
    try {
        got: dict[str, any] = json.loads(reply[reply.index(" ") + 1:]);
        return got.get("data", None);
    } except Exception {
        return None;
    }
}

impl place_tests(w: Work, checks: Checks, port: int, pgbin: str, pgrepo: str) {
    k = Kube(
        w=w,
        name=os.environ.get("CLUSTER", "kubetests"),
        base=os.environ.get("BASE", "ubuntu:24.04"),
        node_image=os.environ.get("NODE_IMAGE", ""),
    );
    pg: HostPg | None = None;
    try {
        k.make();
        ignore = shutil.ignore_patterns(".git", ".jac", "dist", "eco", "jac.lock");
        shutil.copytree(w.repo, w.at("sib/neojac-kubernetes"), ignore=ignore);
        shutil.copytree(pgrepo, w.at("sib/neojac-postgres"), ignore=ignore);
        project = w.at("sib/neojac-kubernetes/tests/place_app");
        write_file(os.path.join(project, "jac.toml"), "[project]\nname = \"kubeplaceapp\"\n");
        built = w.build(project, "web", w.at("sib/neojac-kubernetes/places/kubernetes"));
        target = os.path.join(w.at("share"), "app", "place-web");
        shutil.copy(built, target);
        os.chmod(target, 493);
        db = HostPg(w=w, pgbin=pgbin, port=port, listen=gateway(k));
        pg = db;
        db.make();
        k.deploy(["/opt/app/place-web"]);
        k.kubectl([
            "set",
            "env",
            "deployment/web",
            "DATABASE_URL=" + db.url(),
            "JAC_STORE_TLS=off",
            "JAC_AUTH_TLS=off",
            "JAC_LIMITS_TLS=off",
            "JAC_FILES_TLS=off",
            "JAC_TICKS_OFF=",
        ]);
        k.kubectl(["rollout", "status", "deployment/web", "--timeout=180s"]);
        began = time.time();
        while len(k.pods()) != 2 and time.time() - began < 180.0 {
            time.sleep(1.0);
        }
        deployed = time.time();
        p = k.pods();
        checks.note(len(p) == 2, "the place: two pods run", str(p));
        t1 = Tunnel(k=k, pod=p[0], port=port + 1);
        t2 = Tunnel(k=k, pod=p[1], port=port + 2);
        t1.open();
        t2.open();
        watched = time.time();
        signed = t1.ask(
            "POST",
            "/__jac/auth/register",
            {"username": "alice", "email": "", "password": "correct horse"},
            "",
        );
        got: any = data_of(signed);
        token = str(got.get("token", "")) if isinstance(got, dict) else "";
        t1.ask("POST", "/__jac/call/web/api/add_note", {"args": {"text": "one"}}, token);
        t2.ask("POST", "/__jac/call/web/api/add_note", {"args": {"text": "two"}}, token);
        notes = data_of(t1.ask("POST", "/__jac/call/web/api/my_notes", {"args": {}}, token));
        checks.note(
            token != "" and notes == ["one", "two"],
            "the place: signed up on one pod, notes written on both",
            str(notes) + " " + signed[:200],
        );
        url = str(
            data_of(
                t1.ask(
                    "POST", "/__jac/call/web/api/keep_file", {"args": {"text": "hello file"}}, token
                ),
            ),
        );
        fetched = t2.ask("GET", url, None, token);
        checks.note(
            fetched == "200 hello file",
            "the place: a file made on one pod is read on the other",
            fetched[:200],
        );
        pings = [
            t.ask("POST", "/__jac/call/web/api/ping", {"args": {}}, "").split(" ")[0]
            for t in [t1, t2, t1, t2]
        ];
        checks.note(
            pings == ["200", "200", "200", "429"],
            "the place: a limit of 3 is counted across both pods",
            str(pings),
        );
        id = str(data_of(t1.ask("POST", "/__jac/call/web/api/begin", {"args": {"n": 21}}, "")));
        followed = "";
        began = time.time();
        while time.time() - began < 120.0 {
            followed = str(
                data_of(t2.ask("POST", "/__jac/call/web/api/follow", {"args": {"id": id}}, ""))
            );
            if followed.startswith("done") {
                break;
            }
            time.sleep(1.0);
        }
        checks.note(
            followed == "done 42",
            "the place: a job started on one pod is followed from the other",
            followed,
        );
        time.sleep(max(0.0, 30.0 - (time.time() - watched)));
        ticks = data_of(t1.ask("POST", "/__jac/call/web/api/ticks", {"args": {}}, ""));
        turns = (time.time() - deployed) / 4.0;
        checks.note(
            isinstance(ticks, int) and turns * 0.6 <= ticks and ticks <= turns + 2.0,
            "the place: a scheduled function every 4 s ran once a turn across both pods",
            f"{ticks} runs in {turns * 4.0:.0f} s, {turns:.1f} turns",
        );
        t1.close();
        t2.close();
        k.kubectl(["rollout", "restart", "deployment/web"]);
        k.kubectl(["rollout", "status", "deployment/web", "--timeout=180s"]);
        began = time.time();
        while len(k.pods()) != 2 and time.time() - began < 180.0 {
            time.sleep(1.0);
        }
        p = k.pods();
        t3 = Tunnel(k=k, pod=p[0], port=port + 3);
        t3.open();
        again = data_of(
            t3.ask(
                "POST", "/__jac/auth/login", {"username": "alice", "password": "correct horse"}, ""
            ),
        );
        token = str(again.get("token", "")) if isinstance(again, dict) else "";
        notes = data_of(t3.ask("POST", "/__jac/call/web/api/my_notes", {"args": {}}, token));
        t3.close();
        checks.note(
            notes == ["one", "two"],
            "the place: the account and its notes are kept after every pod is replaced",
            str(notes),
        );
    } except Exception as e {
        checks.note(False, "the place: the tests ran", type(e).__name__ + ": " + str(e)[:600]);
    } finally {
        if pg is not None {
            done: HostPg = pg;
            done.stop();
        }
        k.drop();
    }
}
