our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } my $y = f() + f(); print "$x\n";
