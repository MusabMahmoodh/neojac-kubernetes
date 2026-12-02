impl begin(n: int) -> str {
    j = flow double(n);
    return j.id;
}

impl fail(n: int) -> str {
    j = flow boom(n);
    return j.id;
}

impl follow(id: str) -> str {
    j = Job[int](id=id);
    if not j.done() {
        return "running " + str(j.notes());
    }
    try {
        return "done " + str(wait j) + " " + str(j.notes());
    } except JobFailed as e {
        return "failed " + str(e);
    }
}

impl whoami -> str {
    return os.environ.get("POD_NAME", "");
}
