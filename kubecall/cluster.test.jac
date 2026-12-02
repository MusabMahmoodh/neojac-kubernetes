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
