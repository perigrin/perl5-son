my $x = "a"; my $f = sub { $x = "z"; "b" }; $x .= $f->(); print "$x\n";
