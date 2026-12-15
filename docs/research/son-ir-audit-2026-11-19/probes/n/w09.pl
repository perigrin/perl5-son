our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } my %h = (k => f()); print "$x\n";
