my $x = "a"; my $f = sub { $x = "z"; "b" }; $x = $x . $f->(); print "$x\n";
