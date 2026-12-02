import hashlib;
import json;
import re;
import threading;
import time;
import from common.contract { Host }
import from schedule.contract { Scheduled, Scheduler }
import from kubecall.cluster { Cluster, in_cluster, pod_name, seconds_of, stamp }
import from kubecall.errors { KubeError, failure }

glob RAN: str = "kubeschedule.neojac/ran-at",
     RUNNING: str = "kubeschedule.neojac/running",
     FUNCTION: str = "kubeschedule.neojac/function",
     MANAGED: str = "app.kubernetes.io/managed-by",
     PREFIX_FORM: str = "[a-z0-9]([a-z0-9-]{0,40}[a-z0-9])?";

obj KubeSchedule(Scheduler) {
    has prefix: str = "jac-schedule",
        tick: float = 0.25,
        hold_seconds: int = 30,
        api_seconds: float = 5.0;

    has cluster: Cluster | None postinit,
        me: str postinit;

    def postinit;
    def open(host: dyn Host);
    def api -> Cluster;
    def lease_path(name: str) -> str;
    def start(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]);
    def claim(s: Scheduled, now: float) -> tuple[bool, float];
    def renew(s: Scheduled, running: bool) -> bool;
    def keep(s: Scheduled, stop: list[bool]);
    def turn_of(s: Scheduled, waiting: list[bool], at: int) -> Callable[[], None];
    def keep_time(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]);
}

def lease_name(prefix: str, name: str) -> str;
def may_claim(lease: dict[str, any], name: str, every: float, now: float) -> tuple[bool, float];
def claimed(
    lease: dict[str, any] | None, lname: str, name: str, me: str, now: float, hold: int
) -> dict[str, any];
def run_once(s: Scheduled);
