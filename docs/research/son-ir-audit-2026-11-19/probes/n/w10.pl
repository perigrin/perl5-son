our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } my $r = [f()]; my $s = \(f()); print "$x\n";
