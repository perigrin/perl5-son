our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } for (f()) { } print "$x\n";
