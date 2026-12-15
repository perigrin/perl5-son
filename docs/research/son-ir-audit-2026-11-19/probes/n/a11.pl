sub f { $_[0] = "z" } my @a; f($a[3]); print scalar(@a), "\n";
