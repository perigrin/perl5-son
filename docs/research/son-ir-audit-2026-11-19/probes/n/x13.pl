our $x = "a"; sub f { $x = "z"; "b" } my $r = { k => $x, f() => 1 }; print "$r->{k}\n";
