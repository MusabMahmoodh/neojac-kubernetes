import os;
import sys;

with entry {
    asked = sys.argv[1:];
    known = ["check", "cluster", "native", "cpython", "breaks", "place"];
    if len(asked) == 0 or not all([a in known for a in asked]) {
        sys.stderr.write(
            "usage: neojac run kubetests -- check | cluster | native | cpython | breaks | place "
            "...\n",
        );
        sys.exit(2);
    }
    os.umask(63);
    w = Work(
        neojac=needed("NEOJAC"),
        dir=os.path.abspath(needed("WORK")),
        repo=os.path.dirname(os.getcwd()),
    );
    if not os.path.exists(os.path.join(w.repo, "kubejobs", "jobs.jac")) {
        sys.stderr.write("run this in the tests directory\n");
        sys.exit(2);
    }
    os.mkdir(w.dir);
    if os.environ.get("NEOJAC_CACHE_DIR", "") == "" {
        os.environ["NEOJAC_CACHE_DIR"] = w.at("cache");
    }
    port = int(os.environ.get("PORT", "18100"));
    checks = Checks();
    if "check" in asked {
        check_tests(w, checks);
    }
    hosts: list[str] = [];
    if "cluster" in asked or "native" in asked {
        hosts.append("native");
    }
    if "cluster" in asked or "cpython" in asked {
        hosts.append("cpython");
    }
    if len(hosts) > 0 {
        cluster_tests(w, checks, hosts, port);
    }
    if "place" in asked {
        place_tests(w, checks, port + 70, needed("PGBIN"), needed("PGREPO"));
    }
    if "breaks" in asked {
        break_tests(w, checks, port + 50);
    }
    version = run([w.neojac, "--version"]).out.strip();
    print(f"{checks.ran} checks, {checks.failed} failed; {version}");
    sys.exit(0 if checks.failed == 0 else 1);
}
