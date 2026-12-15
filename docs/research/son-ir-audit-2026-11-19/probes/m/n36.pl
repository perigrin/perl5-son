sub f { $_[0] = 9 } my %h; f($h{new}); my @a; f($a[2]); print join(",", map { $_ // "u" } %h, @a), "\n";
