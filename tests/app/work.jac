import os;
import sys;
import time;

@schedule(interval=10.0)
def tick;

@schedule(interval=4.0)
def slow;

@job
def double(n: int, note: JobNote) -> int;

@job
def boom(n: int, note: JobNote) -> int;
