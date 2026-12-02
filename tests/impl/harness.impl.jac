impl Checks.note(ok: bool, what: str, detail: str = "") {
    self.ran += 1;
    if not ok {
        self.failed += 1;
    }
    if self.quiet {
        return;
    }
    print(f"{'ok' if ok else 'FAILED'}: {what}{': ' + detail if detail != '' else ''}");
    sys.stdout.flush();
}

impl Work.at(name: str) -> str {
    return os.path.join(self.dir, name);
}

impl Work.copy(name: str) -> str {
    there = self.at(name);
    shutil.copytree(
        self.repo, there, ignore=shutil.ignore_patterns(".git", ".jac", "dist", "eco", "jac.lock")
    );
    return there;
}

impl Work.build(project: str, app: str, place: str) -> str {
    must([self.neojac, "build", app, "--place", place], cwd=project);
    dist = os.path.join(project, "dist");
    for found in sorted(os.listdir(dist)) {
        if found == app or found.startswith(app + "-") {
            return os.path.join(dist, found);
        }
    }
    raise RuntimeError(f"neojac build made no {app}");
}

impl Work.place(repo: str) -> str {
    return os.path.join(repo, "tests", "place");
}

impl Work.cpython_app(repo: str, name: str) -> str {
    there = self.at(name);
    if not os.path.exists(there) {
        shutil.copytree(
            os.path.join(repo, "tests", "app"),
            there,
            ignore=shutil.ignore_patterns(".jac", "dist", "eco"),
        );
        wiring = os.path.join(there, "archwire.jac");
        with open(wiring) as f {
            text = f.read();
        }
        write_file(wiring, text.replace(": native {", ": cpython {"));
    }
    return there;
}

impl needed(name: str) -> str {
    got = os.environ.get(name, "");
    if got == "" {
        sys.stderr.write(f"set {name}: see README.md\n");
        sys.exit(2);
    }
    return got;
}

impl run(
    args: list[str],
    env: dict[str, str] = {},
    cwd: str = ".",
    limit: float = 600.0,
    given: str = "",
    stdin_path: str = "",
) -> Ran {
    whole: dict[str, str] = dict(os.environ);
    for (name, value) in env.items() {
        whole[name] = value;
    }
    try {
        if stdin_path != "" {
            with open(stdin_path, "rb") as f {
                done = subprocess.run(
                    args, env=whole, cwd=cwd, timeout=limit, stdin=f, capture_output=True
                );
            }
            return Ran(
                code=done.returncode,
                out=done.stdout.decode("utf-8", "replace"),
                err=done.stderr.decode("utf-8", "replace"),
            );
        }
        done = subprocess.run(
            args,
            env=whole,
            cwd=cwd,
            timeout=limit,
            input=given,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
        );
        return Ran(code=done.returncode, out=done.stdout, err=done.stderr);
    } except subprocess.TimeoutExpired {
        return Ran(code=-1, out="", err=f"still running after {limit} s");
    }
}

impl must(args: list[str], env: dict[str, str] = {}, cwd: str = ".", stdin_path: str = "") -> str {
    got = run(args, env, cwd, 900.0, "", stdin_path);
    if got.code != 0 {
        raise RuntimeError(
            f"{os.path.basename(args[0])} {' '.join(args[1:3])} failed: "
                + (got.out + got.err)[-3000:],
        );
    }
    return got.out;
}

impl write_file(path: str, text: str) {
    with open(path, "w") as f {
        f.write(text);
    }
}
