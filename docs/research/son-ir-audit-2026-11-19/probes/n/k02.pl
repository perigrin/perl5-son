my @c; for my $i (1 .. 3) { push @c, sub { $i * 10 } } print join(",", map { $_->() } @c), "\n";
