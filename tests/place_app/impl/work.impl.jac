impl tick {
    found = [root.shared --> [?:Tick]];
    if len(found) == 0 {
        root.shared ++> Tick(n=1);
    } else {
        found[0].n += 1;
    }
    print("TICK " + os.environ.get("POD_NAME", "") + " " + str(time.time()));
    sys.stdout.flush();
}

impl double(n: int, note: JobNote) -> int {
    note("working", "on " + str(n));
    return n * 2;
}
