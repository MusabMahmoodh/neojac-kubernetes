graph layers {
    layer base { errors; }
    layer api { cluster; }
}

graph import {
    edge Base: base --> api;

    errors ++> cluster { KubeError, failure }
}
