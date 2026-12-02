impl check_tests(w: Work, checks: Checks) {
    dirs = [p for (p, _m) in PACKAGES] + ["tests/app", "tests/place"];
    got = run([w.neojac, "fmt", "--check"] + dirs, cwd=w.repo);
    checks.note(got.code == 0, "formatted", (got.out + got.err).strip()[:300]);
    for (p, module) in PACKAGES {
        d = os.path.join(w.repo, p);
        got = run([w.neojac, "check"], cwd=d);
        checks.note(
            got.code == 0 and got.out.strip() == "",
            f"{p}: check",
            (got.out + got.err).strip()[:600],
        );
        got = run([w.neojac, "test", module + ".jac"], cwd=d);
        checks.note(got.code == 0, f"{p}: tests", (got.out + got.err).strip().split("\n")[-1]);
    }
    app = os.path.join(w.repo, "tests", "app");
    got = run([w.neojac, "check", "--place", w.place(w.repo)], cwd=app);
    checks.note(
        got.code == 0 and got.out.strip() == "",
        "the test app, native: check",
        (got.out + got.err).strip()[:600],
    );
    py = w.cpython_app(w.repo, "app_cpython");
    got = run([w.neojac, "check", "--place", w.place(w.repo)], cwd=py);
    checks.note(
        got.code == 0 and got.out.strip() == "",
        "the test app, cpython: check",
        (got.out + got.err).strip()[:600],
    );
}
