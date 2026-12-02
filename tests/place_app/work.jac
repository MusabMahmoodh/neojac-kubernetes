import os;
import sys;
import time;

node Tick {
    has n: int = 0;
}

@schedule(interval=4.0)
def tick;

@job
def double(n: int, note: JobNote) -> int;
