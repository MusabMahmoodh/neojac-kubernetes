graph layers {
    layer base { harness; }
    layer parts { cluster_suite; }
    layer suites { check_suite | break_suite | place_suite; }
    layer top { main; }
}

graph import {
    edge Base: base --> parts | suites | top;
    edge Parts: parts --> suites | top;
    edge Suites: suites --> top;

    harness ++> cluster_suite { Checks, Ran, Work, must, run, write_file }
    harness ++> check_suite { Checks, PACKAGES, Work, run }
    harness ++> break_suite { Checks, Work, run, write_file }
    harness ++> main { Checks, Work, needed, run }
    cluster_suite ++> break_suite { Kube, deployed, renewal_holds }
    cluster_suite ++> main { cluster_tests }
    check_suite ++> main { check_tests }
    break_suite ++> main { break_tests }
    harness ++> place_suite { Checks, Work, must, run, write_file }
    cluster_suite ++> place_suite { Kube, Tunnel }
    place_suite ++> main { place_tests }
}

graph spaces {
    space cli: native { entry main; }

    app kubetests { run cli; }
}
