my $s = 0; my @f = map { my $i = $_; sub { $s += $i } } 1 .. 3; $_->() for @f; print "$s\n";
