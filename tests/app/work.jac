import os;
import sys;
import time;

@schedule(interval=10.0)
def tick;

@job
def double(n: int, note: JobNote) -> int;

@job
def boom(n: int, note: JobNote) -> int;
