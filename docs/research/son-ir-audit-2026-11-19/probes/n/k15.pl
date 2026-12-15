my $x = "a"; my $f = sub { $_[0] = "z" }; $f->($x); print "$x\n";
