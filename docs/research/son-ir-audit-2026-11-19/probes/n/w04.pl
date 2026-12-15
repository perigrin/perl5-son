our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } my @y = (f(), scalar(f())); print "$x\n";
