impl Cluster.postinit {
    self.namespace = "";
    self.token = "";
    self.token_at = 0.0;
    self.context = None;
    self.turn = threading.Lock();
}

impl Cluster.ready {
    with self.turn {
        if self.context is not None {
            return;
        }
        if self.host == "" {
            self.host = os.environ.get("KUBERNETES_SERVICE_HOST", "");
            port = os.environ.get("KUBERNETES_SERVICE_PORT", "443");
            self.port = int(port) if port.isdigit() else 443;
        }
        if self.host == "" {
            raise KubeError(
                status=0,
                reason="",
                said="is not here: KUBERNETES_SERVICE_HOST is not set, so this program is not "
                    "running in a Kubernetes pod",
            );
        }
        if ":" in self.host and not self.host.startswith("[") {
            self.host = "[" + self.host + "]";
        }
        try {
            with open(os.path.join(self.account, "namespace")) as f {
                self.namespace = f.read().strip();
            }
            self.context = ssl.create_default_context(cafile=os.path.join(self.account, "ca.crt"));
        } except OSError as e {
            raise KubeError(
                status=0,
                reason="",
                said="can't be used: the pod's service account is not mounted at "
                    + self.account
                    + " ("
                    + str(e)
                    + ")",
            );
        }
    }
}

impl Cluster.bearer -> str {
    now = time.monotonic();
    with self.turn {
        if self.token == "" or now - self.token_at >= TOKEN_SECONDS {
            try {
                with open(os.path.join(self.account, "token")) as f {
                    self.token = f.read().strip();
                }
                self.token_at = now;
            } except OSError as e {
                if self.token == "" {
                    raise KubeError(
                        status=0,
                        reason="",
                        said="can't be used: the service account's token can't be read ("
                            + str(e)
                            + ")",
                    );
                }
            }
        }
        return self.token;
    }
}

impl Cluster.send(
    method: str, path: str, body: any = None, content: str = "application/json"
) -> Reply {
    self.ready();
    data: bytes | None = None;
    if body is not None {
        data = json.dumps(body).encode("utf-8");
    }
    attempt = 0;
    forever {
        status = 0;
        got = b"";
        why = "";
        try {
            conn = http.client.HTTPSConnection(
                self.host.strip("[]"), self.port, timeout=self.timeout, context=self.context
            );
            try {
                heads: dict[str, str] = {
                    "Authorization": "Bearer " + self.bearer(),
                    "Accept": "application/json",
                };
                if data is not None {
                    heads["Content-Type"] = content;
                }
                conn.request(method, path, body=data, headers=heads);
                r = conn.getresponse();
                status = r.status;
                got = r.read();
            } finally {
                conn.close();
            }
        } except ssl.SSLCertVerificationError as e {
            raise KubeError(status=0, reason="", said="was refused: its certificate " + str(e));
        } except OSError as e {
            why = type(e).__name__ + " " + str(e);
        } except http.client.HTTPException as e {
            why = type(e).__name__ + " " + str(e);
        }
        if status != 0 and status not in RETRIED {
            return Reply(status=status, body=got);
        }
        again = status == 429 or method == "GET";
        if not again or attempt + 1 >= self.tries {
            if status != 0 {
                return Reply(status=status, body=got);
            }
            raise KubeError(status=0, reason="", said="could not be reached: " + why);
        }
        attempt += 1;
        time.sleep(min(2.0, 0.2 * float(2 ** attempt)) * (0.5 + random.random()));
    }
}

impl Cluster.ask(
    method: str,
    path: str,
    body: any = None,
    content: str = "application/json",
    wanted: list[int] = [200, 201],
) -> any {
    r = self.send(method, path, body, content);
    if r.status not in wanted {
        raise failure(r.status, r.body);
    }
    if len(r.body) == 0 {
        return {};
    }
    return json.loads(r.body.decode("utf-8"));
}

impl Cluster.text(path: str) -> str {
    r = self.send("GET", path);
    if r.status != 200 {
        raise failure(r.status, r.body);
    }
    return r.body.decode("utf-8", "replace");
}

impl in_cluster(timeout: float = 10.0) -> Cluster {
    return Cluster(timeout=timeout);
}

impl stamp(t: float) -> str {
    return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime(
        "%Y-%m-%dT%H:%M:%S.%fZ"
    );
}

impl seconds_of(text: str) -> float {
    if text == "" {
        return 0.0;
    }
    return datetime.datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp();
}

impl selector(labels: dict[str, str]) -> str {
    return quote(",".join([k + "=" + labels[k] for k in sorted(labels.keys())]), safe="");
}

impl pod_name -> str {
    for name in ["POD_NAME", "HOSTNAME"] {
        got = os.environ.get(name, "");
        if got != "" {
            return got;
        }
    }
    return "";
}
