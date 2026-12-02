import os;

obj Edit {
    has path: str,
        old: str,
        new: str;
}

obj Break {
    has name: str,
        package: str,
        module: str,
        want: str,
        edits: list[Edit];
}

glob CLUSTER_PART: str = "@cluster";

def safeguards -> list[Break];
def broken_copy(w: Work, b: Break, at: int) -> str;
def break_tests(w: Work, checks: Checks, port: int);
