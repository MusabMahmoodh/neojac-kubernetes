import json;
import os;
import secrets;
import shutil;
import time;

obj HostPg {
    has w: Work,
        pgbin: str,
        port: int,
        listen: str,
        password: str postinit,
        data: str postinit;

    def postinit;
    def tool(name: str) -> str;
    def make;
    def stop;
    def url -> str;
}

def gateway(k: Kube) -> str;
def data_of(reply: str) -> any;
def place_tests(w: Work, checks: Checks, port: int, pgbin: str, pgrepo: str);
