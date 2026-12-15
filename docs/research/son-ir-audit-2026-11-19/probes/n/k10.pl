my $x = "a"; my $f = sub { $x = "z"; "b" }; print $x . $f->(), "\n";
