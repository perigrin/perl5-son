our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } my $y = (f())[0]; print "$x\n";
