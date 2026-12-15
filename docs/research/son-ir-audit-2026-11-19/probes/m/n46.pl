my @subs = map { my $i = $_; sub { $i } } 1 .. 3; print join("", map { $_->() } @subs), "\n";
