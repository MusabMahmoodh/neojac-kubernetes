import os;
import shutil;
import subprocess;
import sys;
import time;

glob PACKAGES: list[tuple[str, str]] = [
    ("kubecall", "cluster"),
    ("kubejobs", "jobs"),
    ("kubeschedule", "schedule"),
];

obj Ran {
    has code: int,
        out: str,
        err: str;
}

obj Checks {
    has ran: int = 0,
        failed: int = 0,
        quiet: bool = False;

    def note(ok: bool, what: str, detail: str = "");
}

obj Work {
    has neojac: str,
        dir: str,
        repo: str;

    def at(name: str) -> str;
    def copy(name: str) -> str;
    def build(project: str, app: str, place: str) -> str;
    def cpython_app(repo: str, name: str) -> str;
    def place(repo: str) -> str;
}

def needed(name: str) -> str;
def run(
    args: list[str],
    env: dict[str, str] = {},
    cwd: str = ".",
    limit: float = 600.0,
    given: str = "",
    stdin_path: str = "",
) -> Ran;
def must(args: list[str], env: dict[str, str] = {}, cwd: str = ".", stdin_path: str = "") -> str;
def write_file(path: str, text: str);
