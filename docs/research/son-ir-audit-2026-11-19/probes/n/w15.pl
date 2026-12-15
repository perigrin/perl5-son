sub f { return wantarray ? "L" : "S" } print scalar(f()), f(), "\n";
