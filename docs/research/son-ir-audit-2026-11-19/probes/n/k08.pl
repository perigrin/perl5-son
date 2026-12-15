my $x = 1; my $f = sub { $x * 2 }; $x = 5; print $f->(), "\n";
