our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } if (f()) { } print "$x\n";
