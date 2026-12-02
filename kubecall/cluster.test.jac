import http.server;
import os;
import shutil;
import subprocess;
import tempfile;
import threading;

test "a time is written as Kubernetes writes a MicroTime and read back" {
    for t in [0.0, 1764652800.5, 1764652800.123456] {
        s = stamp(t);
        assert s.endswith("Z") and "T" in s, s;
        assert abs(seconds_of(s) - t) < 0.000002, s;
    }
    assert seconds_of("2026-12-02T05:00:00Z") == 1796187600.0;
    assert seconds_of("") == 0.0;
}

test "a label selector is one query value" {
    assert selector({"b": "2", "a/x.y": "1"}) == "a%2Fx.y%3D1%2Cb%3D2";
}

test "a refusal says Kubernetes' reason and message" {
    e = failure(
        409,
        b"{\"kind\":\"Status\",\"reason\":\"AlreadyExists\",\"message\":\"jobs \\\"x\\\" already "
        b"exists\"}",
    );
    assert (e.status, e.reason) == (409, "AlreadyExists");
    assert str(e)
        == "the Kubernetes API answered 409 AlreadyExists: jobs \"x\" already exists", str(e);
    assert failure(502, b"bad gateway").said == "bad gateway";
}

test "a program outside a pod is told so" {
    try {
        Cluster(host="127.0.0.1", account="/nonexistent-kubecall").ready();
        assert False, "no error";
    } except KubeError as e {
        assert "service account is not mounted" in str(e), str(e);
    }
}

glob seen: dict[str, int] = {},
     heard_token: list[str] = [];

class Answers(http.server.BaseHTTPRequestHandler) {
    override def log_message(format: str, *args: any) {}

    def do_GET {
        seen["GET " + self.path] = seen.get("GET " + self.path, 0) + 1;
        heard_token.append(str(self.headers["Authorization"]));
        if self.path == "/busy" {
            self.send_response(503);
            self.send_header("Content-Length", "0");
            self.end_headers();
            return;
        }
        body = b"{\"kind\": \"Pod\"}";
        self.send_response(200);
        self.send_header("Content-Type", "application/json");
        self.send_header("Content-Length", str(len(body)));
        self.end_headers();
        self.wfile.write(body);
    }

    def do_POST {
        seen["POST " + self.path] = seen.get("POST " + self.path, 0) + 1;
        self.rfile.read(int(self.headers["Content-Length"]));
        self.send_response(503);
        self.send_header("Content-Length", "0");
        self.end_headers();
    }
}

def made(d: str, name: str, signer: str) {
    key = os.path.join(d, name + ".key");
    if signer == "" {
        subprocess.run(
            [
                "openssl",
                "req",
                "-x509",
                "-newkey",
                "rsa:2048",
                "-nodes",
                "-days",
                "1",
                "-subj",
                "/CN=" + name,
                "-addext",
                "basicConstraints=critical,CA:TRUE",
                "-addext",
                "keyUsage=critical,keyCertSign,cRLSign",
                "-keyout",
                key,
                "-out",
                os.path.join(d, name + ".crt"),
            ],
            capture_output=True,
            check=True,
        );
        return;
    }
    subprocess.run(
        [
            "openssl",
            "req",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-subj",
            "/CN=" + name,
            "-addext",
            "subjectAltName=IP:127.0.0.1",
            "-keyout",
            key,
            "-out",
            os.path.join(d, name + ".csr"),
        ],
        capture_output=True,
        check=True,
    );
    subprocess.run(
        [
            "openssl",
            "x509",
            "-req",
            "-in",
            os.path.join(d, name + ".csr"),
            "-days",
            "1",
            "-CA",
            os.path.join(d, signer + ".crt"),
            "-CAkey",
            os.path.join(d, signer + ".key"),
            "-copy_extensions",
            "copy",
            "-out",
            os.path.join(d, name + ".crt"),
        ],
        capture_output=True,
        check=True,
    );
}

def account(d: str, name: str, trusts: str) -> str {
    a = os.path.join(d, name);
    os.makedirs(a);
    shutil.copy(os.path.join(d, trusts + ".crt"), os.path.join(a, "ca.crt"));
    with open(os.path.join(a, "namespace"), "w") as f {
        f.write("apps\n");
    }
    with open(os.path.join(a, "token"), "w") as f {
        f.write("token-" + name + "\n");
    }
    return a;
}

test "the API server is reached only with a certificate its CA signed, and a write is never sent "
    "twice" {
    d = tempfile.mkdtemp();
    made(d, "ca", "");
    made(d, "other", "");
    made(d, "server", "ca");
    srv = http.server.ThreadingHTTPSServer(
        ("127.0.0.1", 0),
        Answers,
        certfile=os.path.join(d, "server.crt"),
        keyfile=os.path.join(d, "server.key"),
    );
    t = threading.Thread(target=srv.serve_forever, args=(0.01,));
    t.start();
    try {
        k = Cluster(host="127.0.0.1", port=srv.server_port, account=account(d, "right", "ca"));
        got: dict[str, any] = k.ask("GET", "/api/v1/x");
        assert got == {"kind": "Pod"};
        assert k.namespace == "apps";
        assert heard_token[len(heard_token) - 1] == "Bearer token-right";
        wrong = Cluster(
            host="127.0.0.1", port=srv.server_port, account=account(d, "wrong", "other")
        );
        try {
            wrong.ask("GET", "/api/v1/y");
            assert False, "a server the CA did not sign was reached";
        } except KubeError as e {
            assert "was refused" in str(e), str(e);
        }
        assert seen.get("GET /api/v1/y", 0) == 0;
        assert k.send("POST", "/write", {"a": 1}).status == 503;
        assert seen["POST /write"] == 1, str(seen["POST /write"]);
        assert k.send("GET", "/busy").status == 503;
        assert seen["GET /busy"] == k.tries, str(seen["GET /busy"]);
    } finally {
        srv.shutdown();
        t.join();
        srv.server_close();
        shutil.rmtree(d);
    }
}
