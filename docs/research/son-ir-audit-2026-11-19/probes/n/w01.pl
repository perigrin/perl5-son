our $x = ""; sub f { $x .= defined(wantarray) ? (wantarray ? "L" : "S") : "V"; 0 } my @l = f(); my $s = f(); f(); print "$x\n";
