our $x = ""; sub f { $x .= wantarray ? "L" : "S"; (1, 2, 3) } my $c = () = f(); print "$c $x\n";
