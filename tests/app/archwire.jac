graph layers {
    layer work { work; }
    layer api { api; }
}

graph import {
    edge Work: work --> api;

    work ++> api { boom, double }
}

graph spaces {
    space web: native { api | work; }

    app web { run web; }
}
