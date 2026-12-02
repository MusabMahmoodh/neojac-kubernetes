glob POD: dict[str, any] = {
    "metadata": {"name": "web-1", "namespace": "apps"},
    "spec": {
        "serviceAccountName": "web",
        "nodeSelector": {"pool": "a"},
        "volumes": [
            {"name": "data", "emptyDir": {}},
            {
                "name": "kube-api-access-x1",
                "projected": {"sources": [{"serviceAccountToken": {"path": "token"}}]},
            },
        ],
        "containers": [
            {
                "name": "web",
                "image": "apps/web:1",
                "env": [{"name": "DATABASE_URL", "value": "x"}],
                "workingDir": "/app",
                "ports": [{"containerPort": 8000}],
                "readinessProbe": {"httpGet": {"path": "/", "port": 8000}},
                "volumeMounts": [
                    {"name": "data", "mountPath": "/data"},
                    {"name": "kube-api-access-x1", "mountPath": "/var/run/secrets"},
                ],
            },
            {"name": "proxy", "image": "proxy:1"},
        ],
    },
};

test "a job runs the pod's own program, with its environment, once" {
    job = job_body(POD, "jac-job-ab12", ["/app/web", "--job", "-", "m.f", "/in", "-"], "", 600, 0);
    spec: dict[str, any] = job["spec"];
    assert (spec["backoffLimit"], spec["ttlSecondsAfterFinished"]) == (0, 600);
    assert "activeDeadlineSeconds" not in spec;
    shape: dict[str, any] = spec["template"]["spec"];
    assert shape["restartPolicy"] == "Never";
    assert (shape["serviceAccountName"], shape["nodeSelector"]) == ("web", {"pool": "a"});
    assert len(shape["containers"]) == 1;
    box: dict[str, any] = shape["containers"][0];
    assert (box["image"], box["workingDir"]) == ("apps/web:1", "/app");
    assert box["command"] == ["/app/web", "--job", "-", "m.f", "/in", "-"];
    assert box["env"] == [{"name": "DATABASE_URL", "value": "x"}];
    assert "ports" not in box and "readinessProbe" not in box;
    assert [v["name"] for v in shape["volumes"]] == ["data", INPUT_VOLUME];
    assert [m["mountPath"] for m in box["volumeMounts"]] == ["/data", INPUT_DIR];
    assert job["metadata"]["labels"][JOB_LABEL] == "jac-job-ab12";
    assert spec["template"]["metadata"]["labels"][JOB_LABEL] == "jac-job-ab12";
}

test "a job may take another container and a time limit" {
    job = job_body(POD, "j", ["p"], "proxy", 60, 30);
    assert job["spec"]["activeDeadlineSeconds"] == 30;
    assert job["spec"]["template"]["spec"]["containers"][0]["image"] == "proxy:1";
    try {
        job_body(POD, "j", ["p"], "nothing", 60, 0);
        assert False, "no error";
    } except ValueError as e {
        assert "no container named 'nothing'" in str(e);
    }
}

test "the input belongs to its job" {
    cm = input_body("j", "{\"a\": 1}", "uid-1");
    assert cm["data"][INPUT_FILE] == "{\"a\": 1}";
    owners: list[any] = cm["metadata"].get("ownerReferences", []) or [];
    assert len(owners) == 1 and owners[0].get("uid", "") == "uid-1", str(owners);
}

test "a log is read for the job's own lines, each once" {
    text = "starting\n"
        + marked("note", ["load", "1 of 2"])
        + "\nprint from the app {\"result\": 9}\n"
        + MARK
        + "not json\n"
        + marked("note", ["load", "2 of 2"])
        + "\n"
        + marked("result", {"n": 2});
    st = JobState();
    assert heard(text, st, 0) == 3;
    assert st.notes == [("load", "1 of 2"), ("load", "2 of 2")];
    assert st.done and st.result == {"n": 2} and st.failed == "";
    again = JobState();
    assert heard(text, again, 2) == 3;
    assert again.notes == [] and again.done;
    failed = JobState();
    heard(marked("error", "ValueError: no"), failed, 0);
    assert failed.done and failed.failed == "ValueError: no";
}

test "a job that ended is told apart from one that runs" {
    assert ended_how({"status": {"active": 1}}, []) == "";
    assert ended_how({"status": {"conditions": [{"type": "Complete", "status": "True"}]}}, [])
        == "complete";
    pods: list[any] = [
        {
            "status": {
                "containerStatuses": [
                    {"state": {"terminated": {"reason": "OOMKilled", "exitCode": 137}}},
                ],
            },
        },
    ];
    how = ended_how(
        {
            "status": {
                "conditions": [
                    {"type": "Failed", "status": "True", "reason": "BackoffLimitExceeded"},
                ],
            },
        },
        pods,
    );
    assert how
        == "the job failed: BackoffLimitExceeded, the job's pod ended with OOMKilled (exit 137)", how;
}
