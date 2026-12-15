my @a = (1, 2); my $f = sub { $_[1] = 9 }; $f->(@a); print "@a\n";
