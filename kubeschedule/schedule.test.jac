def lease_of(name: str, ran: float, running: bool, renewed: float, hold: int) -> dict[str, any] {
    return {
        "metadata": {
            "name": "l",
            "resourceVersion": "7",
            "annotations": {FUNCTION: name, RAN: f"{ran:.6f}", RUNNING: "1" if running else "0"},
        },
        "spec": {
            "holderIdentity": "pod-a",
            "leaseDurationSeconds": hold,
            "renewTime": stamp(renewed),
        },
    };
}

test "a function runs once a period, whichever pod asks" {
    now = 1764652800.0;
    assert may_claim(lease_of("m.f", now - 61.0, False, now - 60.0, 30), "m.f", 60.0, now)
        == (True, now + 60.0);
    (may, next_at) = may_claim(
        lease_of("m.f", now - 10.0, False, now - 10.0, 30), "m.f", 60.0, now
    );
    assert not may and next_at == now + 50.0;
}

test "a turn still running is not taken, until its holder stops renewing" {
    now = 1764652800.0;
    (may, next_at) = may_claim(lease_of("m.f", now - 90.0, True, now - 5.0, 30), "m.f", 60.0, now);
    assert not may and abs(next_at - (now + 25.0)) < 0.001, str(next_at);
    assert may_claim(lease_of("m.f", now - 90.0, True, now - 31.0, 30), "m.f", 60.0, now)[0];
}

test "a lease held for another function is refused" {
    try {
        may_claim(lease_of("m.other", 0.0, False, 0.0, 30), "m.f", 60.0, 100.0);
        assert False, "no error";
    } except ValueError as e {
        assert "another function, m.other" in str(e);
    }
}

test "a claim keeps the lease's version, so two pods can't both win" {
    now = 1764652800.0;
    body = claimed(lease_of("m.f", 0.0, False, 0.0, 30), "l", "m.f", "pod-b", now, 30);
    assert body["metadata"].get("resourceVersion", "") == "7";
    assert body["metadata"]["annotations"][RUNNING] == "1";
    assert float(body["metadata"]["annotations"][RAN]) == now;
    assert body["spec"]["holderIdentity"] == "pod-b";
    first = claimed(None, "l", "m.f", "pod-b", now, 30);
    assert "resourceVersion" not in first["metadata"];
}

test "a lease's name is a valid name, the same for the same function" {
    a = lease_name("jac-schedule", "app.tick");
    assert a == lease_name("jac-schedule", "app.tick")
        and a != lease_name("jac-schedule", "app.tock");
    assert len(a) <= 63 and a.startswith("jac-schedule-");
}
