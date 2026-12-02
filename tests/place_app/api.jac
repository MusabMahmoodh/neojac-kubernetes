import os;

node Note {
    has text: str;
}

def:prot add_note(text: str) -> int;
def:prot my_notes -> list[str];
def:prot keep_file(text: str) -> str;
def:pub ticks -> int;
def:pub begin(n: int) -> str;
def:pub follow(id: str) -> str;
def:pub whoami -> str;

@limit(uses=3, per=60.0)
def:pub ping -> str;
