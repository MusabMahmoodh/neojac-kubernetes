import datetime;
import json;
import os;
import shutil;
import subprocess;
import time;
import urllib.error;
import urllib.request;

glob NOTE_ON: str = "('working', 'on 21')",
     NOTE_DONE: str = "('working', 'done with 21')";

obj Kube {
    has w: Work,
        name: str,
        base: str,
        node_image: str;

    def env -> dict[str, str];
    def kubectl(args: list[str], given: str = "") -> Ran;
    def make;
    def drop;
    def deploy(command: list[str]);
    def pods -> list[str];
    def logged(word: str, since: float) -> list[list[str]];
    def holder -> str;
}

obj Tunnel {
    has k: Kube,
        pod: str,
        port: int,
        proc: any = None;

    def open;
    def close;
    def ask(method: str, path: str, body: dict[str, any] | None, token: str) -> str;
    def call(function: str, args: dict[str, any]) -> str;
    def follow(id: str) -> list[str];
}

def rfc3339(t: float) -> str;
def runs_overlap(lines: list[list[str]]) -> int;
def short_gaps(lines: list[list[str]], least: float) -> int;
def host_binary(w: Work, repo: str, host: str) -> tuple[str, list[str]];
def deployed(k: Kube, w: Work, repo: str, host: str);
def host_tests(k: Kube, w: Work, checks: Checks, host: str, port: int);
def renewal_holds(k: Kube, checks: Checks, host: str) -> bool;
def cluster_tests(w: Work, checks: Checks, hosts: list[str], port: int);
