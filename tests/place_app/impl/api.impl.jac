impl add_note(text: str) -> int {
    root ++> Note(text=text);
    return len([root --> [?:Note]]);
}

impl my_notes -> list[str] {
    return sorted([n.text for n in [root --> [?:Note]]]);
}

impl keep_file(text: str) -> str {
    f = File(text.encode("utf-8"), "text/plain");
    return f.url();
}

impl ticks -> int {
    found = [root.shared --> [?:Tick]];
    return found[0].n if len(found) > 0 else 0;
}

impl begin(n: int) -> str {
    j = flow double(n);
    return j.id;
}

impl follow(id: str) -> str {
    j = Job[int](id=id);
    if not j.done() {
        return "running";
    }
    return "done " + str(wait j);
}

impl whoami -> str {
    return os.environ.get("POD_NAME", "");
}

impl ping -> str {
    return "pong";
}
