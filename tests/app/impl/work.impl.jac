impl tick {
    print("TICK " + os.environ.get("POD_NAME", "") + " " + str(time.time()));
    sys.stdout.flush();
}

impl slow {
    print("SLOW start " + os.environ.get("POD_NAME", "") + " " + str(time.time()));
    sys.stdout.flush();
    time.sleep(9.0);
    print("SLOW end " + os.environ.get("POD_NAME", "") + " " + str(time.time()));
    sys.stdout.flush();
}

impl double(n: int, note: JobNote) -> int {
    note("working", "on " + str(n));
    time.sleep(2.0);
    note("working", "done with " + str(n));
    return n * 2;
}

impl boom(n: int, note: JobNote) -> int {
    raise ValueError("boom " + str(n));
}
