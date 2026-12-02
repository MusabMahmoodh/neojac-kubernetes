impl KubeError.__str__ -> str {
    if self.status == 0 {
        return "the Kubernetes API " + self.said;
    }
    return "the Kubernetes API answered " + str(self.status) + " " + self.reason + ": " + self.said;
}

impl failure(status: int, body: bytes) -> KubeError {
    reason = "";
    said = body.decode("utf-8", "replace").strip()[0:300];
    try {
        got: any = json.loads(body.decode("utf-8"));
        if isinstance(got, dict) {
            reason = str(got.get("reason", ""));
            said = str(got.get("message", said))[0:300];
        }
    } except ValueError {}
    return KubeError(status=status, reason=reason, said=said);
}
