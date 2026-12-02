import datetime;
import http.client;
import json;
import os;
import random;
import ssl;
import threading;
import time;
import from urllib.parse { quote }

glob ACCOUNT: str = "/var/run/secrets/kubernetes.io/serviceaccount",
     TOKEN_SECONDS: float = 60.0,
     RETRIED: list[int] = [429, 500, 502, 503, 504];

obj Reply {
    has status: int,
        body: bytes;
}

obj Cluster {
    has host: str = "",
        port: int = 443,
        account: str = ACCOUNT,
        timeout: float = 10.0,
        tries: int = 4;

    has namespace: str postinit,
        token: str postinit,
        token_at: float postinit,
        context: any postinit,
        turn: any postinit;

    def postinit;
    def ready;
    def bearer -> str;
    def send(method: str, path: str, body: any = None, content: str = "application/json") -> Reply;
    def ask(
        method: str,
        path: str,
        body: any = None,
        content: str = "application/json",
        wanted: list[int] = [200, 201],
    ) -> any;
    def text(path: str) -> str;
}

def in_cluster(timeout: float = 10.0) -> Cluster;
def stamp(t: float) -> str;
def seconds_of(text: str) -> float;
def selector(labels: dict[str, str]) -> str;
def pod_name -> str;
