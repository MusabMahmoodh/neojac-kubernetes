import json;

obj KubeError(Exception) {
    has status: int,
        reason: str,
        said: str;

    def __str__ -> str;
}

def failure(status: int, body: bytes) -> KubeError;
