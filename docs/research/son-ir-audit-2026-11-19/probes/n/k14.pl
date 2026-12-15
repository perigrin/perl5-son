my $x = 1; my $f = sub { $x = shift }; $f->($x + 1); $f->($x + 1); print "$x\n";
